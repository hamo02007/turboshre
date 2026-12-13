import 'package:flutter/foundation.dart';

import '../core/models.dart';

enum SortBy { newest, name, size }

/// Search text + sort order shared by every tab of the picker.
class PickerFilter extends ChangeNotifier {
  String query = '';
  SortBy sort = SortBy.newest;

  void setQuery(String q) {
    query = q.trim();
    notifyListeners();
  }

  void setSort(SortBy s) {
    sort = s;
    notifyListeners();
  }

  List<MediaEntry> apply(List<MediaEntry> list, {bool alsoBucket = true}) {
    final q = query.toLowerCase();
    final out = q.isEmpty
        ? List<MediaEntry>.from(list)
        : list
            .where((e) =>
                e.name.toLowerCase().contains(q) ||
                (alsoBucket && e.bucket.toLowerCase().contains(q)) ||
                e.artist.toLowerCase().contains(q))
            .toList();
    switch (sort) {
      case SortBy.newest:
        out.sort((a, b) => b.date.compareTo(a.date));
        break;
      case SortBy.name:
        out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
      case SortBy.size:
        out.sort((a, b) => b.size.compareTo(a.size));
        break;
    }
    return out;
  }
}
