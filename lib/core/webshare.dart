import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'constants.dart';
import 'models.dart';
import 'native.dart';
import 'prefs.dart';
import 'session.dart';
import 'utils.dart';

/// WebShare: a tiny local web server so ANY device with a browser
/// (iPhone, another PC...) can download the selected files and upload
/// files to this device — no app needed.
class WebShareServer extends ChangeNotifier {
  HttpServer? _server;
  int port = 0;
  String token = '';
  bool allowUpload = true;
  List<OutgoingFile> _files = [];
  final List<String> log = [];
  List<ShareItem> Function()? selection;

  bool get running => _server != null;

  Future<List<String>> urls() async {
    final ips = await localIPv4s();
    return [for (final ip in ips) 'http://$ip:$port/$token/'];
  }

  Future<void> start() async {
    if (_server != null) return;
    token = randomHex(3);
    Object? last;
    for (var p = kWebPort; p < kWebPort + 10; p++) {
      try {
        final s = await HttpServer.bind(InternetAddress.anyIPv4, p);
        _server = s;
        port = p;
        break;
      } catch (e) {
        last = e;
      }
    }
    final s = _server;
    if (s == null) throw 'مش قادر أشغّل سيرفر المتصفح: ${last ?? ''}';
    s.listen(_handle, onError: (_) {});
    await refresh();
    _log('السيرفر شغال على المنفذ $port');
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    try {
      await s?.close(force: true);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> refresh() async {
    final sel = selection?.call() ?? const <ShareItem>[];
    _files = await expandItems(sel);
    notifyListeners();
  }

  int get fileCount => _files.length;

  void _log(String s) {
    log.insert(0, s);
    if (log.length > 100) log.removeLast();
    notifyListeners();
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      final seg = req.uri.pathSegments;
      if (seg.isEmpty || seg.first != token) {
        res.statusCode = HttpStatus.notFound;
        res.write('Not found');
        await res.close();
        return;
      }
      if (seg.length == 1 && !req.uri.path.endsWith('/')) {
        await res.redirect(Uri.parse('/$token/'));
        return;
      }
      final route = seg.length > 1 ? seg[1] : '';
      if (route == '' && req.method == 'GET') {
        res.headers.contentType = ContentType.html;
        res.write(_page());
        await res.close();
        return;
      }
      if (route == 'api' && req.method == 'GET') {
        await refresh();
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({
          'name': Cfg.name,
          'upload': allowUpload,
          'files': [
            for (var i = 0; i < _files.length; i++) {'i': i, 'n': _files[i].rel, 's': _files[i].size}
          ],
        }));
        await res.close();
        return;
      }
      if (route == 'd' && seg.length > 2 && req.method == 'GET') {
        await _download(req, int.tryParse(seg[2]) ?? -1);
        return;
      }
      if (route == 'u' && (req.method == 'PUT' || req.method == 'POST')) {
        await _upload(req);
        return;
      }
      res.statusCode = HttpStatus.notFound;
      await res.close();
    } catch (_) {
      try {
        res.statusCode = HttpStatus.internalServerError;
        await res.close();
      } catch (_) {}
    }
  }

  Future<void> _download(HttpRequest req, int i) async {
    final res = req.response;
    if (i < 0 || i >= _files.length) {
      res.statusCode = HttpStatus.notFound;
      await res.close();
      return;
    }
    final f = _files[i];
    final file = File(f.path);
    if (!file.existsSync()) {
      res.statusCode = HttpStatus.notFound;
      await res.close();
      return;
    }
    final size = await file.length();
    var start = 0;
    var end = size - 1;
    final range = req.headers.value(HttpHeaders.rangeHeader);
    if (range != null && range.startsWith('bytes=')) {
      final parts = range.substring(6).split('-');
      final a = int.tryParse(parts[0]);
      final b = parts.length > 1 ? int.tryParse(parts[1]) : null;
      if (a != null) start = a;
      if (b != null) end = b;
      if (start > end || end >= size) {
        res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        res.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
        await res.close();
        return;
      }
      res.statusCode = HttpStatus.partialContent;
      res.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$size');
    }
    final name = baseName(f.rel);
    res.headers.set(HttpHeaders.contentTypeHeader, 'application/octet-stream');
    res.headers.set('Content-Disposition', "attachment; filename*=UTF-8''${Uri.encodeComponent(name)}");
    res.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    res.contentLength = size == 0 ? 0 : end - start + 1;
    if (start == 0) _log('⬇️ تحميل: $name');
    if (size > 0) await res.addStream(file.openRead(start, end + 1));
    await res.close();
  }

  Future<void> _upload(HttpRequest req) async {
    final res = req.response;
    if (!allowUpload) {
      res.statusCode = HttpStatus.forbidden;
      await res.close();
      return;
    }
    final name = safeName(req.uri.queryParameters['name'] ?? 'file');
    final dir = joinPath(Cfg.receiveDir, 'WebShare');
    await Directory(dir).create(recursive: true);
    final path = uniquePath(joinPath(dir, name));
    final sink = File(path).openWrite();
    try {
      await sink.addStream(req);
      await sink.close();
    } catch (e) {
      try {
        await sink.close();
      } catch (_) {}
      try {
        await File(path).delete();
      } catch (_) {}
      rethrow;
    }
    if (Platform.isAndroid) Native.scanFile(path);
    _log('⬆️ استلام: ${baseName(path)}');
    onUploaded?.call(path);
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode({'ok': true, 'name': baseName(path)}));
    await res.close();
  }

  void Function(String path)? onUploaded;

  String _page() => _html;
}

const String _html = r'''<!doctype html>
<html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Turbo Share</title>
<style>
:root{--bg:#0D0F12;--card:#161A20;--line:#252A34;--a:#00E5FF;--b:#3B82F6;--t:#E6EDF3;--s:#8B95A5;--ok:#10B981;--bad:#EF4444}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--t);font-family:system-ui,-apple-system,"Segoe UI",Tahoma,sans-serif}
.w{max-width:760px;margin:0 auto;padding:22px 16px 60px}
h1{margin:0;font-size:26px;background:linear-gradient(90deg,var(--a),var(--b));-webkit-background-clip:text;background-clip:text;color:transparent}
.sub{color:var(--s);font-size:14px;margin:6px 0 22px}
.card{background:var(--card);border:1px solid var(--line);border-radius:18px;padding:16px;margin-bottom:16px}
h2{font-size:15px;margin:0 0 12px;color:var(--a)}
.f{display:flex;align-items:center;gap:12px;padding:10px 0;border-bottom:1px solid var(--line)}
.f:last-child{border-bottom:0}.n{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.z{color:var(--s);font-size:12px}
a.btn,label.btn,button.btn{display:inline-block;background:linear-gradient(90deg,var(--a),var(--b));color:#001018;font-weight:700;border:0;border-radius:12px;padding:9px 14px;text-decoration:none;cursor:pointer;font-size:14px}
.drop{border:2px dashed var(--line);border-radius:16px;padding:26px;text-align:center;color:var(--s)}
.drop.on{border-color:var(--a);color:var(--t)}
.bar{height:6px;background:var(--line);border-radius:6px;overflow:hidden;margin-top:6px}.bar i{display:block;height:100%;width:0;background:linear-gradient(90deg,var(--a),var(--b))}
.ok{color:var(--ok)}.bad{color:var(--bad)}input[type=file]{display:none}
</style></head><body><div class="w">
<h1>Turbo Share</h1><div class="sub" id="who">مشاركة ملفات من المتصفح</div>
<div class="card"><h2>ملفات متاحة للتحميل</h2><div id="list" class="z">بيحمّل…</div></div>
<div class="card" id="up"><h2>ابعت ملفات للجهاز ده</h2>
<div class="drop" id="drop">اسحب الملفات هنا أو<br><br><label class="btn">اختار ملفات<input id="pick" type="file" multiple></label></div>
<div id="q"></div></div>
</div><script>
const fmt=b=>{const u=['B','KB','MB','GB','TB'];let i=0;while(b>=1024&&i<4){b/=1024;i++}return (i?b.toFixed(1):b)+' '+u[i]};
async function load(){try{const r=await fetch('api');const j=await r.json();
document.getElementById('who').textContent='متصل بـ '+j.name;
document.getElementById('up').style.display=j.upload?'':'none';
const l=document.getElementById('list');if(!j.files.length){l.textContent='مفيش ملفات متشاركة دلوقتي';return}
l.innerHTML='';for(const f of j.files){const d=document.createElement('div');d.className='f';
const n=document.createElement('div');n.className='n';n.textContent=f.n;const z=document.createElement('span');z.className='z';z.textContent=fmt(f.s);
const a=document.createElement('a');a.className='btn';a.href='d/'+f.i;a.textContent='تحميل';d.append(n,z,a);l.append(d)}}catch(e){}}
function send(file){const row=document.createElement('div');row.className='f';const n=document.createElement('div');n.className='n';
n.innerHTML='';n.textContent=file.name+' — '+fmt(file.size);const bar=document.createElement('div');bar.className='bar';const i=document.createElement('i');bar.append(i);
const box=document.createElement('div');box.style.flex='1';box.append(n,bar);const st=document.createElement('span');st.className='z';st.textContent='0%';row.append(box,st);
document.getElementById('q').prepend(row);const x=new XMLHttpRequest();x.open('PUT','u?name='+encodeURIComponent(file.name));
x.upload.onprogress=e=>{if(e.lengthComputable){const p=Math.round(e.loaded*100/e.total);i.style.width=p+'%';st.textContent=p+'%'}};
x.onload=()=>{if(x.status==200){i.style.width='100%';st.textContent='تم ✓';st.className='ok'}else{st.textContent='فشل';st.className='bad'}};
x.onerror=()=>{st.textContent='فشل';st.className='bad'};x.send(file)}
document.getElementById('pick').onchange=e=>{for(const f of e.target.files)send(f);e.target.value=''};
const dr=document.getElementById('drop');dr.ondragover=e=>{e.preventDefault();dr.classList.add('on')};dr.ondragleave=()=>dr.classList.remove('on');
dr.ondrop=e=>{e.preventDefault();dr.classList.remove('on');for(const f of e.dataTransfer.files)send(f)};
load();setInterval(load,5000);
</script></body></html>''';
