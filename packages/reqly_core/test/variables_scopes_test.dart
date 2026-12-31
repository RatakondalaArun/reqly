import 'package:reqly_core/reqly_core.dart';
import 'package:test/test.dart';

void main() {
  test('explain lists every definition, winner first; entries keep winners', () {
    final chain = VariableScopeChain([
      VariableScope.fromVariables(ScopeKind.global, [Variable(key: 'base', value: 'https://api.acme.dev')]),
      VariableScope.fromVariables(
        ScopeKind.environment,
        [Variable(key: 'base', value: 'http://localhost:8080'), Variable(id: 's1', key: 'token', secret: true)],
        label: 'Development',
        secretValues: {'s1': 'abcdefgh12345678'},
      ),
    ]);
    final hits = chain.explain('base');
    expect(hits.map((h) => h.scope.kind), [ScopeKind.environment, ScopeKind.global]);
    expect(hits.first.value, 'http://localhost:8080');
    final token = chain.entries.firstWhere((e) => e.name == 'token');
    expect(token.secret, isTrue);
    expect(token.shown, '•••• 5678');
    expect(chain.entries.map((e) => e.name), ['base', 'token']);
  });

  test('a secret that could not be read is reported as unavailable', () {
    final chain = VariableScopeChain([
      VariableScope.fromVariables(ScopeKind.environment, [Variable(id: 'x', key: 'api_key', secret: true)]),
    ]);
    expect(chain.isUnavailableSecret('api_key'), isTrue);
    final r = const RequestBuilder().resolve(RequestSpec(url: 'https://x.dev/?k={{api_key}}'), chain);
    expect(r.warnings.single, contains('secret whose value is unavailable'));
  });

  test('scopes of one kind keep their order: nearest folder wins', () {
    final chain = VariableScopeChain([
      const VariableScope(ScopeKind.global, {'x': 'g'}),
      const VariableScope(ScopeKind.collection, {'x': 'inner'}, label: 'Inner'),
      const VariableScope(ScopeKind.collection, {'x': 'outer', 'y': 'o'}, label: 'Outer'),
    ]);
    expect(chain.lookup('x')!.value, 'inner');
    expect(chain.explain('x').map((e) => e.scope.label), ['Inner', 'Outer', null]);
    expect(chain.lookup('y')!.scope!.label, 'Outer');
  });

  test('disabled and duplicate names are skipped within a scope', () {
    final scope = VariableScope.fromVariables(ScopeKind.global, [
      Variable(key: 'a', value: '1', enabled: false),
      Variable(key: 'a', value: '2'),
      Variable(key: 'a', value: '3'),
    ]);
    expect(scope.values, {'a': '2'});
  });

  test('bulk edit round trip keeps ids, secrets and disabled lines', () {
    final existing = [
      Variable(id: '1', key: 'base', value: 'http://x'),
      Variable(id: '2', key: 'token', value: 'tok-secret', secret: true),
      Variable(id: '3', key: 'debug', value: 'true', enabled: false),
    ];
    final text = BulkVariables.format(existing);
    expect(text, 'base: http://x\ntoken: ••••\n# debug: true');
    final back = BulkVariables.parse('$text\nnew_one: https://a:b@c\n\nbase: http://y', existing);
    expect(back.map((v) => v.key), ['base', 'token', 'debug', 'new_one']);
    expect(back[0].id, '1');
    expect(back[0].value, 'http://x', reason: 'first line wins over a repeat');
    expect(back[1].value, 'tok-secret');
    expect(back[1].secret, isTrue);
    expect(back[2].enabled, isFalse);
    expect(back[3].value, 'https://a:b@c');
    final replaced = BulkVariables.parse('token: new-value', existing);
    expect(replaced.single.value, 'new-value');
    expect(replaced.single.secret, isTrue);
  });
}
