/// The HTTP methods Reqly can send.
enum HttpMethod {
  get('GET'),
  post('POST'),
  put('PUT'),
  patch('PATCH'),
  delete('DELETE'),
  head('HEAD'),
  options('OPTIONS');

  const HttpMethod(this.label);

  /// The method as sent on the wire, for example `GET`.
  final String label;

  /// Whether a request with this method normally carries a body.
  bool get allowsBody => this != get && this != head;

  /// Parses a method name case-insensitively. Returns null when unknown.
  static HttpMethod? tryParse(String value) {
    final upper = value.trim().toUpperCase();
    for (final m in values) {
      if (m.label == upper) return m;
    }
    return null;
  }

  /// Parses a method name, falling back to GET when unknown.
  static HttpMethod parse(String value) => tryParse(value) ?? get;
}
