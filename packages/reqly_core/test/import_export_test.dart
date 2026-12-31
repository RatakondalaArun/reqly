import 'dart:convert';
import 'dart:io';

import 'package:reqly_core/reqly_core.dart';
import 'package:test/test.dart';

String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

BundleFolder folderNamed(BundleFolder f, String name) =>
    f.folders.firstWhere((c) => c.name == name, orElse: () => throw StateError('no folder $name'));

RequestSpec requestNamed(BundleFolder f, String name) {
  for (final r in f.requests) {
    if (r.name == name) return r;
  }
  for (final c in f.folders) {
    try {
      return requestNamed(c, name);
    } on StateError {
      continue;
    }
  }
  throw StateError('no request $name');
}

void main() {
  group('Postman v2.1', () {
    late Bundle b;
    late BundleFolder root;
    setUp(() {
      b = importText(fixture('postman_v21.json'));
      root = b.folders.single;
    });

    test('collection becomes one folder with variables, auth and order', () {
      expect(b.format, BundleFormat.postmanCollection);
      expect(b.formatLabel, 'Postman Collection v2.1');
      expect(root.name, 'Acme API');
      expect(root.description, 'Acme public API');
      expect(root.auth, const BearerAuth(token: '{{access_token}}'));
      expect(root.variables.map((v) => (v.key, v.secret, v.enabled)), [
        ('base_url', false, true),
        ('access_token', true, true),
        ('old', false, false),
      ]);
      expect(root.folders.map((f) => f.name), ['Users']);
      expect(root.requests.map((r) => r.name), ['Upload', 'Login', 'Search']);
      expect(folderNamed(root, 'Users').requests.map((r) => r.name), ['List users', 'Get user']);
      expect(b.requestCount, 6);
    });

    test('url, query (with disabled), headers, dynamic values', () {
      final list = requestNamed(root, 'List users');
      expect(list.url, '{{base_url}}/users?page=1&size=20');
      expect(list.params.map((p) => (p.key, p.enabled)), [('page', true), ('size', true), ('debug', false)]);
      expect(list.headers.last.value, r'{{$uuid}}', reason: r'$randomUUID maps to $uuid');
      expect(list.headers.last.enabled, isFalse);
      expect(list.auth, const InheritAuth());
      expect(list.origin, RequestOrigin.postman);
    });

    test('path variables, folder auth, bodies, unsupported auth', () {
      final get = requestNamed(root, 'Get user');
      expect(get.pathParams.single.key, 'id');
      expect(get.pathParams.single.value, '42');
      final admin = folderNamed(folderNamed(root, 'Users'), 'Admin');
      expect(admin.auth, const ApiKeyAuth(name: 'X-Admin', value: '{{admin}}'));
      final create = requestNamed(root, 'Create user');
      expect(create.body, isA<JsonBody>());
      expect((create.body as JsonBody).text, contains(r'{{$timestamp}}'));
      expect((create.body as JsonBody).text, contains(r'{{$randomCity}}'));
      final upload = requestNamed(root, 'Upload');
      expect(upload.auth, const NoAuth());
      final parts = (upload.body as MultipartBody).parts;
      expect(parts.map((p) => (p.key, p.kind)), [('title', MultipartKind.text), ('file', MultipartKind.file)]);
      expect(parts.last.filePaths, ['/tmp/report.pdf']);
      expect(requestNamed(root, 'Login').body, isA<FormUrlEncodedBody>());
      expect(requestNamed(root, 'Login').auth, const NoAuth());
      expect((requestNamed(root, 'Search').body as JsonBody).text, contains('users'));
    });

    test('scripts are kept as data on the request, never as anything runnable', () {
      final list = requestNamed(root, 'List users');
      final events = list.extras[postmanEventsKey]! as List;
      expect(postmanScriptText(events.single as Map), contains('pm.test'));
    });

    test('report lists what came in, what is kept, what is unsupported', () {
      final text = b.issues.map((i) => '${i.message} [${i.note}]').join('\n');
      expect(text, contains('6 requests, 2 folders [imported]'));
      expect(text, contains('3 collection variables (1 secret)'));
      expect(text, contains('1 pre-request / test scripts [kept, not run]'));
      expect(text, contains('1 scripts on the collection or folders'));
      expect(text, contains('OAuth 2.0 auth on 1 item [unsupported, set to No auth]'));
      expect(text, contains('GraphQL body'));
      expect(text, contains(r'$randomCity'));
      expect(text, contains('1 saved example responses [not imported]'));
    });
  });

  test('Postman v2.0: string URLs, object auth, description object', () {
    final b = importText(fixture('postman_v20.json'));
    expect(b.formatLabel, 'Postman Collection v2.0');
    final ping = b.folders.single.requests.first;
    expect(ping.url, 'https://legacy.dev/ping?x=1');
    expect(ping.params.single.key, 'x');
    expect(ping.auth, const BasicAuth(username: 'ada', password: '{{pw}}'));
    expect(ping.description, 'Checks the service');
    expect(b.folders.single.requests.last.url, 'https://legacy.dev/plain');
  });

  test('Postman environment: secrets and disabled values', () {
    final b = importText(fixture('postman_env.json'));
    expect(b.format, BundleFormat.postmanEnvironment);
    final env = b.environments.single;
    expect(env.name, 'Staging');
    expect(env.variables.where((v) => v.secret).map((v) => v.key), ['token', 'pw']);
    expect(env.variables.last.enabled, isFalse);
    expect(b.issues.map((i) => i.message), contains('2 secret values'));
  });

  group('OpenAPI 3.0 YAML', () {
    late Bundle b;
    late BundleFolder root;
    setUp(() {
      b = importText(fixture('openapi_30.yaml'));
      root = b.folders.single;
    });

    test('servers become environments with base_url and empty secrets', () {
      expect(b.formatLabel, 'OpenAPI 3.0.3');
      expect(b.environments.map((e) => e.name), ['Production', 'staging.petstore.dev']);
      final prod = b.environments.first.variables;
      expect(prod.first.value, 'https://eu.petstore.dev/v1');
      expect(b.environments.last.variables.first.value, 'https://staging.petstore.dev/v1');
      expect(prod.where((v) => v.secret).map((v) => v.key), containsAll(['token', 'api_key']));
      expect(prod.where((v) => v.secret).every((v) => v.value == ''), isTrue);
    });

    test('grouped by tag; root security on the folder; operation overrides', () {
      expect(root.name, 'Pet Store');
      expect(root.auth, const BearerAuth(token: '{{token}}'));
      expect(root.folders.map((f) => f.name), ['pets', 'store']);
      expect(root.requests.map((r) => r.name), ['Health', 'Remote']);
      expect(requestNamed(root, 'List pets').auth, const InheritAuth());
      expect(requestNamed(root, 'Delete pet').auth, const NoAuth());
      expect(requestNamed(root, 'Health').auth, const ApiKeyAuth(name: 'X-API-Key', value: '{{api_key}}'));
      expect(requestNamed(root, 'Upload photo').auth, const NoAuth(), reason: 'oauth2 is unsupported');
    });

    test('parameters: query, header, path, cookie', () {
      final list = requestNamed(root, 'List pets');
      expect(list.url, '{{base_url}}/pets?limit=10');
      expect(list.params.map((p) => (p.key, p.value, p.enabled)), [('limit', '10', true), ('cursor', '', false)]);
      expect(list.headers.map((h) => h.key), ['X-Request-Id', 'Cookie']);
      expect(list.headers.last.value, 'session=abc');
      final show = requestNamed(root, 'showPet');
      expect(show.url, '{{base_url}}/pets/{petId}');
      expect(show.pathParams.single.key, 'petId');
      expect(show.pathParams.single.value, '7');
      expect(show.extras['openapiOperationId'], 'showPet');
    });

    test('bodies: JSON example from schema with ref cycle; multipart file part', () {
      final create = requestNamed(root, 'Create pet');
      final body = jsonDecode((create.body as JsonBody).text) as Map<String, Object?>;
      expect(body['name'], 'Rex');
      expect(body.containsKey('id'), isFalse, reason: 'readOnly properties are left out');
      expect(body['tags'], ['string']);
      expect((body['owner']! as Map)['name'], 'string');
      expect(create.headers.first.value, 'application/json');
      final upload = requestNamed(root, 'Upload photo');
      final parts = (upload.body as MultipartBody).parts;
      expect(parts.map((p) => (p.key, p.kind, p.value)), [
        ('caption', MultipartKind.text, 'Cute'),
        ('photo', MultipartKind.file, ''),
      ]);
    });

    test('report: credentials, oauth, cookie, remote ref (not fetched)', () {
      final text = b.issues.map((i) => '${i.message} [${i.note}]').join('\n');
      expect(text, contains('7 operations in 2 folders'));
      expect(text, contains('OAuth 2.0 security on 1 operation'));
      expect(text, contains('1 cookie parameters'));
      expect(text, contains('https://example.com/schemas/remote.json'));
      expect(text, contains('not fetched'));
    });

    test('group by paths', () {
      final byPath = OpenApiImporter.parse(decodeDocument(fixture('openapi_30.yaml')), grouping: OpenApiGrouping.paths);
      expect(byPath.folders.single.folders.map((f) => f.name), ['pets', 'store', 'health', 'remote']);
    });
  });

  test('OpenAPI 3.1 JSON: type arrays, examples, no servers', () {
    final b = importText(fixture('openapi_31.json'));
    final req = b.folders.single.requests.single;
    expect(req.name, 'POST /items');
    expect(jsonDecode((req.body as JsonBody).text), {'n': 5});
    expect(b.environments.single.name, 'Default');
  });

  group('limits and errors', () {
    test('unknown, malformed, swagger, too large', () {
      expect(() => importText('{"hello": 1}'), throwsA(isA<ImportException>()));
      expect(() => importText('{"info": '), throwsA(isA<ImportException>()));
      expect(() => importText('openapi: [unclosed'), throwsA(isA<ImportException>()));
      expect(
        () => importText('{"swagger": "2.0"}'),
        throwsA(isA<ImportException>().having((e) => e.message, 'message', contains('Swagger 2.0'))),
      );
      expect(() => importText(' ' * (ImportLimits.maxBytes + 1)), throwsA(isA<ImportException>()));
    });

    test('too deep and too many requests', () {
      Map<String, Object?> nest(int n) => n == 0
          ? {'name': 'r', 'request': 'https://x'}
          : {
              'name': 'f',
              'item': [nest(n - 1)],
            };
      final deep = {
        'info': {'name': 'd', 'schema': 'https://schema.getpostman.com/json/collection/v2.1.0/collection.json'},
        'item': [nest(40)],
      };
      expect(
        () => importText(jsonEncode(deep)),
        throwsA(isA<ImportException>().having((e) => e.message, 'message', contains('nested'))),
      );
      final many = {
        'info': {'name': 'm', 'schema': 'https://schema.getpostman.com/json/collection/v2.1.0/collection.json'},
        'item': [
          for (var i = 0; i <= ImportLimits.maxRequests; i++) {'name': '$i', 'request': 'https://x'},
        ],
      };
      expect(
        () => importText(jsonEncode(many)),
        throwsA(isA<ImportException>().having((e) => e.path, 'path', 'item[10000]')),
      );
    });

    test('a bad URL names where it is', () {
      final bad = {
        'info': {'name': 'b', 'schema': 'https://schema.getpostman.com/json/collection/v2.1.0/collection.json'},
        'item': [
          {
            'name': 'x',
            'request': {'url': 5},
          },
        ],
      };
      expect(
        () => importText(jsonEncode(bad)),
        throwsA(isA<ImportException>().having((e) => e.path, 'path', 'item[0].request.url')),
      );
    });
  });

  group('round trips', () {
    test('Reqly to Reqly is lossless (new ids) and secrets are opt-in', () {
      final source = importText(fixture('postman_v21.json'));
      final withEnv = Bundle(
        format: source.format,
        formatLabel: source.formatLabel,
        name: 'Acme',
        folders: source.folders,
        requests: [
          RequestSpec(
            name: 'Root',
            url: 'https://r',
            tags: ['smoke'],
            variables: [Variable(key: 'pw', value: 'p-secret', secret: true)],
          ),
        ],
        environments: [
          BundleEnvironment(
            name: 'Dev',
            color: 'green',
            variables: [Variable(key: 't', value: 'env-secret', secret: true)],
          ),
        ],
        globals: [Variable(key: 'g', value: '1')],
      );
      final plain = ReqlyExporter.export(withEnv);
      expect(plain, isNot(contains('env-secret')));
      expect(plain, isNot(contains('p-secret')));
      expect(plain, isNot(contains('tok-secret-1234')));
      final back = importText(plain);
      expect(back.format, BundleFormat.reqly);
      expect(back.requestCount, source.requestCount + 1);
      expect(back.environments.single.color, 'green');
      expect(back.environments.single.variables.single.secret, isTrue);
      expect(back.issues.map((i) => i.message), contains('3 secret variables without values'));
      final root = back.requests.single;
      expect(root.tags, ['smoke']);
      expect(root.id, isNot(withEnv.requests.single.id));

      final full = importText(ReqlyExporter.export(withEnv, includeSecrets: true));
      expect(full.environments.single.variables.single.value, 'env-secret');
      expect(full.requests.single.variables.single.value, 'p-secret');
      final list = requestNamed(full.folders.single, 'List users');
      expect(list.params.length, 3);
      expect(list.extras[postmanEventsKey], isNotNull);
      expect(folderNamed(folderNamed(full.folders.single, 'Users'), 'Admin').auth, isA<ApiKeyAuth>());
    });

    test('Postman to Reqly to Postman keeps requests, auth, variables, scripts', () {
      final source = importText(fixture('postman_v21.json'));
      final out = PostmanCollectionExporter.export(source);
      expect(out, isNot(contains('tok-secret-1234')), reason: 'secrets are left out by default');
      final again = importText(out);
      final a = source.folders.single;
      final b = again.folders.single;
      expect(b.name, a.name);
      expect(b.auth, a.auth);
      expect(
        b.variables.map((v) => (v.key, v.secret, v.enabled)),
        a.variables.map((v) => (v.key, v.secret, v.enabled)),
      );
      expect(again.requestCount, source.requestCount);
      final list = requestNamed(b, 'List users');
      expect(list.url, '{{base_url}}/users?page=1&size=20');
      expect(list.params.map((p) => p.enabled), [true, true, false]);
      expect(list.extras[postmanEventsKey], isNotNull);
      expect(requestNamed(b, 'Get user').pathParams.single.value, '42');
      expect((requestNamed(b, 'Upload').body as MultipartBody).parts.last.filePaths, ['/tmp/report.pdf']);
      expect(PostmanCollectionExporter.export(source, includeSecrets: true), contains('tok-secret-1234'));
    });

    test('Postman environment round trip', () {
      final env = importText(fixture('postman_env.json')).environments.single;
      final out = PostmanEnvironmentExporter.export(env);
      expect(out, isNot(contains('stg-secret-9999')));
      final back = importText(out).environments.single;
      expect(
        back.variables.map((v) => (v.key, v.secret, v.enabled)),
        env.variables.map((v) => (v.key, v.secret, v.enabled)),
      );
      expect(
        importText(PostmanEnvironmentExporter.export(env, includeSecrets: true)).environments.single.variables[1].value,
        'stg-secret-9999',
      );
    });
  });

  test('cURL secret fields: found and moved into a request secret variable', () {
    final spec = CurlImporter.parse(
      'curl -X POST https://x.dev/login -H "Content-Type: application/json" '
      "--data-raw '{\"email\": \"a@b.c\", \"password\": \"hun\\\"ter2\"}'",
    ).spec;
    final field = SecretFields.find(spec)!;
    expect(field.key, 'password');
    expect(field.value, 'hun"ter2');
    expect(field.suggestedName, 'login_password');
    final moved = SecretFields.moveToVariable(spec, field, 'login_password');
    expect((moved.body as JsonBody).text, contains('"password": "{{login_password}}"'));
    expect((moved.body as JsonBody).text, isNot(contains('hun')));
    expect(moved.variables.single.secret, isTrue);
    expect(moved.variables.single.value, 'hun"ter2');
    expect(SecretFields.find(moved), isNull);
  });
}
