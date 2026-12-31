import 'package:reqly_core/reqly_core.dart';
import 'package:test/test.dart';

void main() {
  group('PathParams.names', () {
    test('finds :name and {name} segments in the path only', () {
      expect(PathParams.names('https://x.dev:8443/users/:id/posts/{postId}'), ['id', 'postId']);
      expect(PathParams.names('{{base}}/orgs/:org/users/:id?x=:nope#:frag'), ['org', 'id']);
      expect(PathParams.names('http://localhost:3000/'), isEmpty);
      expect(PathParams.names('https://x.dev/files/{id}.json'), ['id']);
    });

    test('ignores {{variables}}, mid-segment colons and repeats', () {
      expect(PathParams.names('https://x.dev/{{v}}/a:b/:id/:id'), ['id']);
      expect(PathParams.names('https://x.dev/time/12:30'), isEmpty);
    });
  });

  test('sync keeps values by name and follows URL order', () {
    final old = [KeyValue(id: 'k1', key: 'id', value: '42'), KeyValue(key: 'gone', value: 'x')];
    final rows = PathParams.sync('/orgs/:org/users/:id', old);
    expect(rows.map((r) => '${r.key}=${r.value}'), ['org=', 'id=42']);
    expect(rows.last.id, 'k1');
  });

  group('RequestBuilder path variables', () {
    final chain = VariableScopeChain([
      const VariableScope(ScopeKind.environment, {'base': 'https://api.dev', 'uid': 'u 1'}),
    ]);

    test('substitutes, encodes and resolves variables in values', () {
      final spec = RequestSpec(
        url: '{{base}}/users/:id/files/{name}?q=1',
        pathParams: [
          KeyValue(key: 'id', value: '{{uid}}'),
          KeyValue(key: 'name', value: 'a/b.txt'),
        ],
      );
      final r = const RequestBuilder().resolve(spec, chain);
      expect(r.uri.toString(), 'https://api.dev/users/u%201/files/a%2Fb.txt?q=1');
      expect(r.warnings, isEmpty);
    });

    test('warns and keeps the segment when a value is empty', () {
      final r = const RequestBuilder().resolve(RequestSpec(url: 'https://x.dev/users/:id'), chain);
      expect(r.uri.path, '/users/:id');
      expect(r.warnings.single, contains(':id has no value'));
    });

    test('stale stored rows are re-synced with the URL', () {
      final spec = RequestSpec(
        url: 'https://x.dev/a/:id',
        pathParams: [
          KeyValue(key: 'id', value: '7'),
          KeyValue(key: 'old', value: '1'),
        ],
      );
      expect(const RequestBuilder().resolve(spec, chain).uri.path, '/a/7');
    });
  });

  test('cURL import fills path rows; JSON round-trips them', () {
    final spec = CurlImporter.parse('curl https://x.dev/users/:id').spec;
    expect(spec.pathParams.single.key, 'id');
    final back = RequestSpec.fromJson(
      spec.copyWith(pathParams: [spec.pathParams.single.copyWith(value: '9')]).toJson(),
    );
    expect(back.pathParams.single.value, '9');
  });
}
