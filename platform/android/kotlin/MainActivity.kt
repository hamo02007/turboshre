package com.m7mdov.turbo_share

import android.Manifest
import android.annotation.SuppressLint
import android.annotation.TargetApi
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattServer
import android.bluetooth.BluetoothGattServerCallback
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.location.LocationManager
import android.media.MediaScannerConnection
import android.media.ThumbnailUtils
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.net.wifi.WifiManager
import android.net.wifi.WifiNetworkSpecifier
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pGroup
import android.net.wifi.p2p.WifiP2pManager
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.provider.MediaStore
import android.provider.Settings
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.security.SecureRandom
import java.util.UUID
import java.util.concurrent.Executors

@SuppressLint("MissingPermission")
class MainActivity : FlutterActivity() {
    private val serviceUuid: UUID = UUID.fromString("7a1f0e10-5c3b-4a8e-9d2f-1b6c3e8a4d11")
    private val charUuid: UUID = UUID.fromString("7a1f0e11-5c3b-4a8e-9d2f-1b6c3e8a4d11")
    private val nameUuid: UUID = UUID.fromString("0000fff7-0000-1000-8000-00805f9b34fb")

    private val worker = Executors.newSingleThreadExecutor()
    private val thumbs = Executors.newFixedThreadPool(2)
    private val ui = Handler(Looper.getMainLooper())

    private val permCode = 4411
    private var permResult: MethodChannel.Result? = null

    private var multicastLock: WifiManager.MulticastLock? = null
    private var wifiLockHp: WifiManager.WifiLock? = null
    private var wifiLockLl: WifiManager.WifiLock? = null
    private var hotspot: WifiManager.LocalOnlyHotspotReservation? = null

    private var p2p: WifiP2pManager? = null
    private var p2pCh: WifiP2pManager.Channel? = null
    private var p2pOwner = false

    private var gattServer: BluetoothGattServer? = null
    private var advertiser: BluetoothLeAdvertiser? = null
    private var advCallback: AdvertiseCallback? = null
    @Volatile private var pairPayload: ByteArray = ByteArray(0)

    private var scanSink: EventChannel.EventSink? = null
    private var scanCallback: ScanCallback? = null
    private var netCallback: ConnectivityManager.NetworkCallback? = null
    private var fgRunning = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "turbo_share/native").setMethodCallHandler { call, result ->
            handle(call, result)
        }
        EventChannel(messenger, "turbo_share/ble_scan").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                scanSink = events
                startScan()
            }

            override fun onCancel(arguments: Any?) {
                stopScan()
                scanSink = null
            }
        })
    }

    override fun onDestroy() {
        try { stopBeacon() } catch (e: Exception) {}
        try { stopScan() } catch (e: Exception) {}
        try { stopHotspot() } catch (e: Exception) {}
        try { p2pRemove() } catch (e: Exception) {}
        try { releaseWifi() } catch (e: Exception) {}
        try { setMulticast(false) } catch (e: Exception) {}
        try { keepAwake(false) } catch (e: Exception) {}
        try { fgStop() } catch (e: Exception) {}
        worker.shutdown()
        thumbs.shutdown()
        super.onDestroy()
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                "requestPermissions" -> requestPerms(call.argument<String>("group") ?: "", result)
                "hasPermissions" -> result.success(
                    permsFor(call.argument<String>("group") ?: "").all {
                        checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
                    }
                )
                "hasAllFiles" -> result.success(hasAllFiles())
                "openAllFilesSettings" -> { openAllFilesSettings(); result.success(null) }
                "canInstall" -> result.success(canInstall())
                "openInstallSettings" -> { openInstallSettings(); result.success(null) }
                "locationOn" -> result.success(locationOn())
                "openLocationSettings" -> {
                    try { startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)) } catch (e: Exception) {}
                    result.success(null)
                }
                "openFile" -> result.success(openFile(call.argument<String>("path") ?: ""))
                "queryMedia" -> {
                    val type = call.argument<String>("type") ?: "image"
                    worker.execute {
                        val list: List<Map<String, Any?>> = try { queryMedia(type) } catch (e: Exception) { emptyList() }
                        ui.post { result.success(list) }
                    }
                }
                "listApps" -> worker.execute {
                    val list: List<Map<String, Any?>> = try { listApps() } catch (e: Exception) { emptyList() }
                    ui.post { result.success(list) }
                }
                "videoThumb" -> {
                    val p = call.argument<String>("path") ?: ""
                    thumbs.execute {
                        val bytes: ByteArray? = try { videoThumb(p) } catch (e: Exception) { null }
                        ui.post { result.success(bytes) }
                    }
                }
                "deviceName" -> result.success(deviceName())
                "downloadsDir" -> {
                    @Suppress("DEPRECATION")
                    val d = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                    result.success(d.absolutePath)
                }
                "externalRoot" -> {
                    @Suppress("DEPRECATION")
                    val d = Environment.getExternalStorageDirectory()
                    result.success(d.absolutePath)
                }
                "appExternalDir" -> result.success(getExternalFilesDir(null)?.absolutePath)
                "scanFile" -> {
                    val p = call.argument<String>("path")
                    if (p != null) MediaScannerConnection.scanFile(applicationContext, arrayOf(p), null, null)
                    result.success(null)
                }
                "fgStart" -> {
                    fgStart(call.argument<String>("title") ?: "Turbo Share", call.argument<String>("text") ?: "")
                    result.success(null)
                }
                "fgUpdate" -> {
                    fgUpdate(
                        call.argument<String>("title") ?: "Turbo Share",
                        call.argument<String>("text") ?: "",
                        call.argument<Int>("progress") ?: -1
                    )
                    result.success(null)
                }
                "fgStop" -> { fgStop(); result.success(null) }
                "multicast" -> { setMulticast(call.argument<Boolean>("on") == true); result.success(null) }
                "keepAwake" -> { keepAwake(call.argument<Boolean>("on") == true); result.success(null) }
                "wifiOn" -> result.success(wifiManager().isWifiEnabled)
                "linkInfo" -> result.success(linkInfo())
                "startHotspot" -> startHotspot(result)
                "stopHotspot" -> { stopHotspot(); result.success(null) }
                "p2pCreate" -> p2pCreate(result)
                "p2pJoin" -> p2pJoin(call.argument<String>("ssid") ?: "", call.argument<String>("pass") ?: "", result)
                "p2pRemove" -> { p2pRemove(); result.success(null) }
                "btEnabled" -> result.success(adapter()?.isEnabled == true)
                "enableBt" -> { enableBt(); result.success(null) }
                "startBeacon" -> startBeacon(
                    call.argument<String>("payload") ?: "{}",
                    call.argument<String>("name") ?: "",
                    result
                )
                "stopBeacon" -> { stopBeacon(); result.success(null) }
                "blePair" -> blePair(call.argument<String>("id") ?: "", result)
                "connectWifi" -> connectWifi(
                    call.argument<String>("ssid") ?: "",
                    call.argument<String>("pass") ?: "",
                    call.argument<Int>("sec") ?: 1,
                    result
                )
                "releaseWifi" -> { releaseWifi(); result.success(null) }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("NATIVE", e.message ?: e.toString(), null)
        }
    }

    // ------------------------------------------------------------ permissions (version aware)
    private fun permsFor(group: String): List<String> {
        val l = ArrayList<String>()
        val sdk = Build.VERSION.SDK_INT
        when (group) {
            "media" -> {
                if (sdk >= 33) {
                    l.add(Manifest.permission.READ_MEDIA_IMAGES)
                    l.add(Manifest.permission.READ_MEDIA_VIDEO)
                    l.add(Manifest.permission.READ_MEDIA_AUDIO)
                } else {
                    l.add(Manifest.permission.READ_EXTERNAL_STORAGE)
                    if (sdk <= 29) l.add(Manifest.permission.WRITE_EXTERNAL_STORAGE)
                }
            }
            "nearby" -> {
                if (sdk >= 31) {
                    l.add(Manifest.permission.BLUETOOTH_SCAN)
                    l.add(Manifest.permission.BLUETOOTH_ADVERTISE)
                    l.add(Manifest.permission.BLUETOOTH_CONNECT)
                }
                if (sdk >= 33) {
                    l.add(Manifest.permission.NEARBY_WIFI_DEVICES)
                } else {
                    l.add(Manifest.permission.ACCESS_FINE_LOCATION)
                    l.add(Manifest.permission.ACCESS_COARSE_LOCATION)
                }
                if (sdk <= 29) l.add(Manifest.permission.WRITE_EXTERNAL_STORAGE)
            }
            "notify" -> {
                if (sdk >= 33) l.add(Manifest.permission.POST_NOTIFICATIONS)
            }
        }
        return l
    }

    private fun requestPerms(group: String, result: MethodChannel.Result) {
        val missing = permsFor(group).filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        if (missing.isEmpty()) { result.success(true); return }
        if (permResult != null) { result.success(false); return }
        permResult = result
        requestPermissions(missing.toTypedArray(), permCode)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == permCode) {
            val r = permResult
            permResult = null
            r?.success(grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED })
        }
    }

    private fun hasAllFiles(): Boolean =
        if (Build.VERSION.SDK_INT >= 30) Environment.isExternalStorageManager()
        else checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED

    private fun openAllFilesSettings() {
        if (Build.VERSION.SDK_INT >= 30) {
            try {
                startActivity(Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:$packageName")))
            } catch (e: Exception) {
                startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
            }
        } else {
            requestPermissions(
                arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE, Manifest.permission.WRITE_EXTERNAL_STORAGE),
                permCode + 1
            )
        }
    }

    private fun canInstall(): Boolean = packageManager.canRequestPackageInstalls()

    private fun openInstallSettings() {
        try {
            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
        } catch (e: Exception) {
            try { startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS)) } catch (e2: Exception) {}
        }
    }

    private fun locationOn(): Boolean {
        return try {
            val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
            if (Build.VERSION.SDK_INT >= 28) lm.isLocationEnabled
            else lm.isProviderEnabled(LocationManager.GPS_PROVIDER) || lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        } catch (e: Exception) {
            true
        }
    }

    // ------------------------------------------------------------ open / install received files
    private fun mimeOf(f: File): String {
        val ext = f.extension.lowercase()
        if (ext == "apk") return "application/vnd.android.package-archive"
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: "*/*"
    }

    /** Returns ok | no_app | need_install_permission | error */
    private fun openFile(path: String): String {
        val f = File(path)
        if (!f.exists()) return "error"
        val mime = mimeOf(f)
        if (mime == "application/vnd.android.package-archive" && !canInstall()) {
            openInstallSettings()
            return "need_install_permission"
        }
        return try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", f)
            val i = Intent(Intent.ACTION_VIEW)
            i.setDataAndType(uri, mime)
            i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(i)
            "ok"
        } catch (e: ActivityNotFoundException) {
            "no_app"
        } catch (e: Exception) {
            "error"
        }
    }

    // ------------------------------------------------------------ foreground transfer service
    private fun fgStart(title: String, text: String) {
        val i = Intent(this, TransferService::class.java)
        i.putExtra("title", title)
        i.putExtra("text", text)
        try {
            startForegroundService(i)
            fgRunning = true
        } catch (e: Exception) {
            fgRunning = false
        }
    }

    private fun fgUpdate(title: String, text: String, progress: Int) {
        if (!fgRunning) return
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
            nm.notify(TransferService.NOTIF_ID, TransferService.build(this, title, text, progress))
        } catch (e: Exception) {}
    }

    private fun fgStop() {
        fgRunning = false
        try { stopService(Intent(this, TransferService::class.java)) } catch (e: Exception) {}
    }

    // ------------------------------------------------------------ media & apps
    @Suppress("DEPRECATION")
    private fun queryMedia(type: String): List<Map<String, Any?>> {
        val uri = when (type) {
            "video" -> MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            "audio" -> MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
            else -> MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        }
        val cols = ArrayList<String>()
        cols.add(MediaStore.MediaColumns.DATA)
        cols.add(MediaStore.MediaColumns.DISPLAY_NAME)
        cols.add(MediaStore.MediaColumns.SIZE)
        cols.add(MediaStore.MediaColumns.DATE_MODIFIED)
        when (type) {
            "image" -> cols.add(MediaStore.Images.ImageColumns.BUCKET_DISPLAY_NAME)
            "video" -> {
                cols.add(MediaStore.Video.VideoColumns.BUCKET_DISPLAY_NAME)
                cols.add(MediaStore.Video.VideoColumns.DURATION)
                cols.add(MediaStore.MediaColumns.WIDTH)
                cols.add(MediaStore.MediaColumns.HEIGHT)
            }
            "audio" -> {
                cols.add(MediaStore.Audio.AudioColumns.ARTIST)
                cols.add(MediaStore.Audio.AudioColumns.ALBUM)
                cols.add(MediaStore.Audio.AudioColumns.DURATION)
            }
        }
        val out = ArrayList<Map<String, Any?>>()
        val cursor = contentResolver.query(uri, cols.toTypedArray(), null, null, MediaStore.MediaColumns.DATE_MODIFIED + " DESC")
            ?: return out
        cursor.use { c ->
            fun idx(name: String) = c.getColumnIndex(name)
            val iData = idx(MediaStore.MediaColumns.DATA)
            val iName = idx(MediaStore.MediaColumns.DISPLAY_NAME)
            val iSize = idx(MediaStore.MediaColumns.SIZE)
            val iDate = idx(MediaStore.MediaColumns.DATE_MODIFIED)
            val iBucket = idx("bucket_display_name")
            val iDur = idx("duration")
            val iW = idx(MediaStore.MediaColumns.WIDTH)
            val iH = idx(MediaStore.MediaColumns.HEIGHT)
            val iArtist = idx("artist")
            val iAlbum = idx("album")
            while (c.moveToNext() && out.size < 30000) {
                val path = if (iData >= 0) c.getString(iData) else null
                if (path.isNullOrEmpty()) continue
                val f = File(path)
                val name = (if (iName >= 0) c.getString(iName) else null) ?: f.name
                var size = if (iSize >= 0) c.getLong(iSize) else 0L
                if (size <= 0L) size = f.length()
                val m = HashMap<String, Any?>()
                m["path"] = path
                m["name"] = name
                m["size"] = size
                m["date"] = if (iDate >= 0) c.getLong(iDate) * 1000L else f.lastModified()
                m["bucket"] = (if (iBucket >= 0) c.getString(iBucket) else null) ?: (f.parentFile?.name ?: "")
                if (iDur >= 0) m["duration"] = c.getLong(iDur)
                if (iW >= 0) m["width"] = c.getInt(iW)
                if (iH >= 0) m["height"] = c.getInt(iH)
                if (iArtist >= 0) m["artist"] = c.getString(iArtist) ?: ""
                if (iAlbum >= 0) m["album"] = c.getString(iAlbum) ?: ""
                out.add(m)
            }
        }
        return out
    }

    @Suppress("DEPRECATION")
    private fun listApps(): List<Map<String, Any?>> {
        val pm = packageManager
        val out = ArrayList<Map<String, Any?>>()
        for (ai in pm.getInstalledApplications(0)) {
            val isSystem = (ai.flags and ApplicationInfo.FLAG_SYSTEM) != 0
            val updated = (ai.flags and ApplicationInfo.FLAG_UPDATED_SYSTEM_APP) != 0
            if (isSystem && !updated) continue
            val path = ai.sourceDir ?: continue
            val label = try { pm.getApplicationLabel(ai).toString() } catch (e: Exception) { ai.packageName }
            val icon: ByteArray? = try { drawableToPng(pm.getApplicationIcon(ai)) } catch (e: Exception) { null }
            val splits = ai.splitSourceDirs?.size ?: 0
            val f = File(path)
            out.add(
                mapOf(
                    "name" to label,
                    "pkg" to ai.packageName,
                    "path" to path,
                    "size" to f.length(),
                    "date" to f.lastModified(),
                    "splits" to splits,
                    "icon" to icon
                )
            )
        }
        out.sortBy { (it["name"] as? String)?.lowercase() ?: "" }
        return out
    }

    private fun drawableToPng(d: Drawable): ByteArray {
        val size = 96
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        d.setBounds(0, 0, size, size)
        d.draw(canvas)
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
        bmp.recycle()
        return out.toByteArray()
    }

    @Suppress("DEPRECATION")
    private fun videoThumb(path: String): ByteArray? {
        val bmp = ThumbnailUtils.createVideoThumbnail(path, MediaStore.Images.Thumbnails.MINI_KIND) ?: return null
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.JPEG, 70, out)
        bmp.recycle()
        return out.toByteArray()
    }

    private fun deviceName(): String {
        try {
            val n = Settings.Global.getString(contentResolver, Settings.Global.DEVICE_NAME)
            if (!n.isNullOrBlank()) return n
        } catch (e: Exception) {
        }
        return "${Build.MANUFACTURER} ${Build.MODEL}"
    }

    // ------------------------------------------------------------ wifi helpers
    private fun wifiManager(): WifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager

    private fun setMulticast(on: Boolean) {
        if (on) {
            if (multicastLock == null) {
                val lock = wifiManager().createMulticastLock("turbo_share")
                lock.setReferenceCounted(false)
                lock.acquire()
                multicastLock = lock
            }
        } else {
            try { multicastLock?.release() } catch (e: Exception) {}
            multicastLock = null
        }
    }

    /** Keeps the Wi-Fi radio in full-power mode (no power-save naps) during transfers. */
    @Suppress("DEPRECATION")
    private fun keepAwake(on: Boolean) {
        if (on) {
            if (wifiLockHp == null) {
                val l = wifiManager().createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "turbo_share:hp")
                l.setReferenceCounted(false)
                l.acquire()
                wifiLockHp = l
            }
            if (wifiLockLl == null && Build.VERSION.SDK_INT >= 29) {
                val l = wifiManager().createWifiLock(WifiManager.WIFI_MODE_FULL_LOW_LATENCY, "turbo_share:ll")
                l.setReferenceCounted(false)
                l.acquire()
                wifiLockLl = l
            }
        } else {
            try { wifiLockHp?.release() } catch (e: Exception) {}
            try { wifiLockLl?.release() } catch (e: Exception) {}
            wifiLockHp = null
            wifiLockLl = null
        }
    }

    @Suppress("DEPRECATION")
    private fun linkInfo(): Map<String, Any?> {
        val m = HashMap<String, Any?>()
        try {
            val info = wifiManager().connectionInfo
            m["freq"] = info?.frequency ?: 0
            m["mbps"] = info?.linkSpeed ?: 0
            if (Build.VERSION.SDK_INT >= 29) {
                m["tx"] = info?.txLinkSpeedMbps ?: 0
                m["rx"] = info?.rxLinkSpeedMbps ?: 0
            }
        } catch (e: Exception) {}
        m["wifiOn"] = try { wifiManager().isWifiEnabled } catch (e: Exception) { false }
        m["p2p"] = p2pOwner
        return m
    }

    // ------------------------------------------------------------ TURBO: Wi-Fi Direct (5 GHz)
    private fun p2pInit(): Boolean {
        if (p2p == null) {
            val m = getSystemService(Context.WIFI_P2P_SERVICE) as? WifiP2pManager ?: return false
            p2p = m
            p2pCh = m.initialize(this, mainLooper, null)
        }
        return p2pCh != null
    }

    private fun rand(n: Int, chars: String): String {
        val r = SecureRandom()
        val sb = StringBuilder()
        repeat(n) { sb.append(chars[r.nextInt(chars.length)]) }
        return sb.toString()
    }

    private fun p2pReason(code: Int): String = when (code) {
        WifiP2pManager.P2P_UNSUPPORTED -> "الجهاز ده مش بيدعم Wi-Fi Direct"
        WifiP2pManager.BUSY -> "الواي فاي مشغول دلوقتي — اقفل نقطة الاتصال العادية وجرّب تاني"
        else -> "فشل تشغيل وضع التيربو (كود $code)"
    }

    /** Creates a Wi-Fi Direct group (we are the group owner, IP 192.168.49.1). */
    private fun p2pCreate(result: MethodChannel.Result) {
        if (!p2pInit()) { result.error("P2P", "الجهاز ده مش بيدعم Wi-Fi Direct", null); return }
        if (!wifiManager().isWifiEnabled) { result.error("P2P", "شغّل الواي فاي الأول (مش لازم تتصل بشبكة)", null); return }
        val m = p2p!!
        val ch = p2pCh!!
        var replied = false
        fun fail(msg: String) { if (!replied) { replied = true; result.error("P2P", msg, null) } }
        fun ok(g: WifiP2pGroup) {
            if (replied) return
            replied = true
            p2pOwner = true
            val freq = if (Build.VERSION.SDK_INT >= 29) g.frequency else 0
            result.success(mapOf("ssid" to (g.networkName ?: ""), "pass" to (g.passphrase ?: ""), "freq" to freq))
        }
        fun readGroup(tries: Int) {
            m.requestGroupInfo(ch) { g ->
                if (g != null && g.isGroupOwner && !g.networkName.isNullOrEmpty()) ok(g)
                else if (tries > 0) ui.postDelayed({ readGroup(tries - 1) }, 400)
                else fail("وضع التيربو اشتغل بس مقدرتش أقرا بيانات الشبكة — جرّب تاني")
            }
        }
        fun create(bands: List<Int>) {
            val listener = object : WifiP2pManager.ActionListener {
                override fun onSuccess() { ui.postDelayed({ readGroup(15) }, 300) }
                override fun onFailure(reason: Int) {
                    if (bands.size > 1) create(bands.drop(1)) else fail(p2pReason(reason))
                }
            }
            if (Build.VERSION.SDK_INT >= 29 && bands.isNotEmpty() && bands[0] >= 0) {
                val cfg = p2pConfig(
                    "DIRECT-TS-" + rand(4, "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"),
                    rand(12, "abcdefghijkmnpqrstuvwxyz23456789"),
                    bands[0]
                )
                m.createGroup(ch, cfg, listener)
            } else {
                m.createGroup(ch, listener)
            }
        }
        // 5 GHz first (fastest), then automatic, then the legacy API.
        val bands = if (Build.VERSION.SDK_INT >= 29)
            listOf(WifiP2pConfig.GROUP_OWNER_BAND_5GHZ, WifiP2pConfig.GROUP_OWNER_BAND_AUTO, -1)
        else listOf(-1)
        m.removeGroup(ch, object : WifiP2pManager.ActionListener {
            override fun onSuccess() { ui.postDelayed({ create(bands) }, 300) }
            override fun onFailure(reason: Int) { create(bands) }
        })
        ui.postDelayed({ fail("انتهت مهلة تشغيل وضع التيربو") }, 25000)
    }

    @TargetApi(29)
    private fun p2pConfig(name: String, pass: String, band: Int): WifiP2pConfig =
        WifiP2pConfig.Builder()
            .setNetworkName(name)
            .setPassphrase(pass)
            .setGroupOperatingBand(band)
            .build()

    /** Joins a Wi-Fi Direct group with its name + passphrase (no prompt, Android 10+). */
    private fun p2pJoin(ssid: String, pass: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 29 || ssid.isEmpty()) { result.success(false); return }
        if (!p2pInit()) { result.success(false); return }
        if (!wifiManager().isWifiEnabled) { result.success(false); return }
        val m = p2p!!
        val ch = p2pCh!!
        var replied = false
        val cfg = p2pConfig(ssid, pass, WifiP2pConfig.GROUP_OWNER_BAND_AUTO)
        m.connect(ch, cfg, object : WifiP2pManager.ActionListener {
            override fun onSuccess() { if (!replied) { replied = true; result.success(true) } }
            override fun onFailure(reason: Int) { if (!replied) { replied = true; result.success(false) } }
        })
        ui.postDelayed({ if (!replied) { replied = true; result.success(false) } }, 15000)
    }

    private fun p2pRemove() {
        p2pOwner = false
        val m = p2p ?: return
        val ch = p2pCh ?: return
        try { m.cancelConnect(ch, null) } catch (e: Exception) {}
        try { m.removeGroup(ch, null) } catch (e: Exception) {}
    }

    // ------------------------------------------------------------ hotspot (receiver)
    private fun startHotspot(result: MethodChannel.Result) {
        val cur = hotspot
        if (cur != null) { result.success(hotspotInfo(cur)); return }
        var replied = false
        try {
            wifiManager().startLocalOnlyHotspot(object : WifiManager.LocalOnlyHotspotCallback() {
                override fun onStarted(reservation: WifiManager.LocalOnlyHotspotReservation?) {
                    hotspot = reservation
                    if (!replied) {
                        replied = true
                        if (reservation != null) result.success(hotspotInfo(reservation))
                        else result.error("HOTSPOT", "فشل تشغيل نقطة الاتصال", null)
                    }
                }

                override fun onStopped() {
                    hotspot = null
                }

                override fun onFailed(reason: Int) {
                    if (!replied) {
                        replied = true
                        result.error("HOTSPOT", hotspotError(reason), null)
                    }
                }
            }, ui)
        } catch (e: Exception) {
            if (!replied) {
                replied = true
                result.error("HOTSPOT", "تعذّر تشغيل نقطة الاتصال: ${e.message ?: ""}", null)
            }
        }
    }

    private fun hotspotError(reason: Int): String = when (reason) {
        1 -> "مفيش قناة واي فاي متاحة. جرّب تاني."
        3 -> "اقفل نقطة الاتصال العادية (Hotspot) من الإعدادات وجرّب تاني."
        4 -> "الجهاز ده مانع إنشاء نقطة اتصال."
        else -> "فشل تشغيل نقطة الاتصال. اتأكد إن الواي فاي مفتوح."
    }

    @Suppress("DEPRECATION")
    private fun hotspotInfo(r: WifiManager.LocalOnlyHotspotReservation): Map<String, Any?> {
        var ssid = ""
        var pass = ""
        var sec = 1
        if (Build.VERSION.SDK_INT >= 30) {
            val c = r.softApConfiguration
            ssid = c.ssid ?: ""
            pass = c.passphrase ?: ""
            sec = c.securityType
        } else {
            val c = r.wifiConfiguration
            ssid = c?.SSID ?: ""
            pass = c?.preSharedKey ?: ""
        }
        return mapOf("ssid" to ssid.trim('"'), "pass" to pass.trim('"'), "sec" to sec)
    }

    private fun stopHotspot() {
        try { hotspot?.close() } catch (e: Exception) {}
        hotspot = null
    }

    // ------------------------------------------------------------ bluetooth
    private fun btManager(): BluetoothManager? = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager

    private fun adapter(): BluetoothAdapter? = btManager()?.adapter

    private fun enableBt() {
        try {
            startActivity(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE))
        } catch (e: Exception) {
            try { startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS)) } catch (e2: Exception) {}
        }
    }

    private fun startBeacon(payload: String, name: String, result: MethodChannel.Result) {
        val bm = btManager()
        val ad = bm?.adapter
        if (bm == null || ad == null) { result.error("BT", "الجهاز ده مفيهوش بلوتوث", null); return }
        if (!ad.isEnabled) { result.error("BT_OFF", "البلوتوث مقفول", null); return }
        stopBeacon()
        pairPayload = payload.toByteArray(Charsets.UTF_8)

        val server: BluetoothGattServer? = bm.openGattServer(this, object : BluetoothGattServerCallback() {
            override fun onCharacteristicReadRequest(
                device: BluetoothDevice,
                requestId: Int,
                offset: Int,
                characteristic: BluetoothGattCharacteristic
            ) {
                val data = pairPayload
                val chunk = if (offset >= data.size) ByteArray(0) else data.copyOfRange(offset, data.size)
                try {
                    gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, offset, chunk)
                } catch (e: Exception) {
                }
            }
        })
        if (server == null) { result.error("BT", "تعذّر تشغيل خادم البلوتوث", null); return }
        val service = BluetoothGattService(serviceUuid, BluetoothGattService.SERVICE_TYPE_PRIMARY)
        service.addCharacteristic(
            BluetoothGattCharacteristic(
                charUuid,
                BluetoothGattCharacteristic.PROPERTY_READ,
                BluetoothGattCharacteristic.PERMISSION_READ
            )
        )
        server.addService(service)
        gattServer = server

        val adv = ad.bluetoothLeAdvertiser
        if (adv == null) { result.error("BT_ADV", "جهازك مش بيدعم الإعلان بالبلوتوث (BLE)", null); return }

        var shortName = name
        while (shortName.isNotEmpty() && shortName.toByteArray(Charsets.UTF_8).size > 20) {
            shortName = shortName.dropLast(1)
        }
        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
            .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_HIGH)
            .setConnectable(true)
            .build()
        val data = AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .addServiceUuid(ParcelUuid(serviceUuid))
            .build()
        val scanResp = AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .addServiceData(ParcelUuid(nameUuid), shortName.toByteArray(Charsets.UTF_8))
            .build()
        val cb = object : AdvertiseCallback() {
            override fun onStartFailure(errorCode: Int) {}
        }
        advertiser = adv
        advCallback = cb
        adv.startAdvertising(settings, data, scanResp, cb)
        result.success(true)
    }

    private fun stopBeacon() {
        try {
            val cb = advCallback
            if (cb != null) advertiser?.stopAdvertising(cb)
        } catch (e: Exception) {
        }
        advCallback = null
        advertiser = null
        try { gattServer?.close() } catch (e: Exception) {}
        gattServer = null
    }

    private fun startScan() {
        val ad = adapter()
        if (ad == null || !ad.isEnabled) {
            scanSink?.error("BT_OFF", "البلوتوث مقفول", null)
            return
        }
        val scanner = ad.bluetoothLeScanner
        if (scanner == null) {
            scanSink?.error("BT", "البحث بالبلوتوث مش متاح", null)
            return
        }
        stopScan()
        val cb = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, r: ScanResult) {
                val nb = r.scanRecord?.getServiceData(ParcelUuid(nameUuid))
                val name = if (nb != null && nb.isNotEmpty()) String(nb, Charsets.UTF_8) else ""
                val ev = mapOf("id" to r.device.address, "name" to name, "rssi" to r.rssi)
                ui.post { scanSink?.success(ev) }
            }

            override fun onScanFailed(errorCode: Int) {
                ui.post { scanSink?.error("SCAN", "فشل البحث بالبلوتوث (كود $errorCode)", null) }
            }
        }
        scanCallback = cb
        try {
            val filter = ScanFilter.Builder().setServiceUuid(ParcelUuid(serviceUuid)).build()
            val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()
            scanner.startScan(listOf(filter), settings, cb)
        } catch (e: Exception) {
            scanCallback = null
            scanSink?.error("SCAN", e.message ?: "فشل البحث بالبلوتوث", null)
        }
    }

    private fun stopScan() {
        val cb = scanCallback ?: return
        scanCallback = null
        try { adapter()?.bluetoothLeScanner?.stopScan(cb) } catch (e: Exception) {}
    }

    private fun blePair(address: String, result: MethodChannel.Result) {
        val ad = adapter()
        if (ad == null || !ad.isEnabled) { result.error("BT_OFF", "البلوتوث مقفول", null); return }
        stopScan()
        val device: BluetoothDevice? = try { ad.getRemoteDevice(address) } catch (e: Exception) { null }
        if (device == null) { result.error("BLE", "عنوان بلوتوث غير صالح", null); return }

        var done = false
        var gattRef: BluetoothGatt? = null

        fun finish(ok: String?, err: String?) {
            ui.post {
                if (!done) {
                    done = true
                    if (ok != null) result.success(ok) else result.error("BLE", err ?: "فشل الاتصال بالبلوتوث", null)
                    try { gattRef?.disconnect() } catch (e: Exception) {}
                    ui.postDelayed({ try { gattRef?.close() } catch (e: Exception) {} }, 500)
                }
            }
        }

        fun handleValue(value: ByteArray?, status: Int) {
            if (status == BluetoothGatt.GATT_SUCCESS && value != null && value.isNotEmpty()) {
                finish(String(value, Charsets.UTF_8), null)
            } else {
                finish(null, "تعذّر قراءة بيانات الاتصال من الجهاز التاني")
            }
        }

        val cb = object : BluetoothGattCallback() {
            override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
                if (newState == BluetoothProfile.STATE_CONNECTED) {
                    if (!gatt.requestMtu(517)) gatt.discoverServices()
                } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                    finish(null, "انقطع اتصال البلوتوث (كود $status)")
                }
            }

            override fun onMtuChanged(gatt: BluetoothGatt, mtu: Int, status: Int) {
                gatt.discoverServices()
            }

            override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
                val ch = gatt.getService(serviceUuid)?.getCharacteristic(charUuid)
                if (ch == null) {
                    finish(null, "الجهاز التاني مش فاتح وضع الاستقبال")
                    return
                }
                if (!gatt.readCharacteristic(ch)) finish(null, "تعذّر طلب بيانات الاتصال")
            }

            @Deprecated("Deprecated in Java")
            override fun onCharacteristicRead(gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic, status: Int) {
                @Suppress("DEPRECATION")
                handleValue(characteristic.value, status)
            }

            override fun onCharacteristicRead(
                gatt: BluetoothGatt,
                characteristic: BluetoothGattCharacteristic,
                value: ByteArray,
                status: Int
            ) {
                handleValue(value, status)
            }
        }
        gattRef = device.connectGatt(this, false, cb, BluetoothDevice.TRANSPORT_LE)
        ui.postDelayed({ finish(null, "انتهت مهلة الاتصال بالبلوتوث") }, 20000)
    }

    // ------------------------------------------------------------ join normal hotspot (sender)
    private fun connectWifi(ssid: String, pass: String, sec: Int, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 29) {
            try { startActivity(Intent(Settings.ACTION_WIFI_SETTINGS)) } catch (e: Exception) {}
            result.success(false)
            return
        }
        connectWifiQ(ssid, pass, sec, result)
    }

    @TargetApi(29)
    private fun connectWifiQ(ssid: String, pass: String, sec: Int, result: MethodChannel.Result) {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        releaseWifi()
        val b = WifiNetworkSpecifier.Builder().setSsid(ssid)
        if (pass.isNotEmpty()) {
            if (sec == 3) b.setWpa3Passphrase(pass) else b.setWpa2Passphrase(pass)
        }
        val req = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(b.build())
            .build()
        var replied = false
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                cm.bindProcessToNetwork(network)
                ui.post {
                    if (!replied) {
                        replied = true
                        result.success(true)
                    }
                }
            }

            override fun onUnavailable() {
                ui.post {
                    if (!replied) {
                        replied = true
                        result.success(false)
                    }
                }
            }
        }
        netCallback = cb
        cm.requestNetwork(req, cb, 30000)
    }

    private fun releaseWifi() {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        try { cm.bindProcessToNetwork(null) } catch (e: Exception) {}
        val cb = netCallback ?: return
        netCallback = null
        try { cm.unregisterNetworkCallback(cb) } catch (e: Exception) {}
    }
}
