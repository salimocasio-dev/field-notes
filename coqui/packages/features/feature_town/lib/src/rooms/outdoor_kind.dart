/// The kind of open-air place a room id names.
enum OutdoorKind { plaza, park, beach, fort, busStop }

/// The open-air kind a room id names, by whole `_` words (`bus_stop`, not
/// `business`; `park`, not `parking`), or null.
OutdoorKind? namedOutdoorKind(String id) {
  final t = id.toLowerCase().split('_').toSet();
  if (t.any(const {'beach', 'shore', 'sea'}.contains)) return OutdoorKind.beach;
  if (t.contains('park')) return OutdoorKind.park;
  if (t.contains('fort')) return OutdoorKind.fort;
  if (t.contains('bus')) return OutdoorKind.busStop;
  return null;
}

/// Returns the [OutdoorKind] for [id], defaulting to [OutdoorKind.plaza].
OutdoorKind outdoorKindOf(String id) =>
    namedOutdoorKind(id) ?? OutdoorKind.plaza;
