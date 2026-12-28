typedef BreederPageKey = ({String? cursor, int? page});

class BreederPage<T> {
  const BreederPage(this.items, {this.next});

  final List<T> items;
  final BreederPageKey? next;
}
