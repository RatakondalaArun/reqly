import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reqly_app/data/db/database.dart';
import 'package:reqly_app/data/repositories/environment_repository.dart';
import 'package:reqly_app/data/repositories/repositories.dart';
import 'package:reqly_app/data/repositories/transfer_repository.dart';
import 'package:reqly_app/data/secrets/secret_store.dart';
import 'package:reqly_core/reqly_core.dart';

import 'helpers.dart';

String fixture(String name) => File('../../packages/reqly_core/test/fixtures/$name').readAsStringSync();

void main() {
  late AppDatabase db;
  late MemoryBackend backend;
  late SecretStore secrets;
  late WorkspaceRepository repo;
  late EnvironmentRepository envs;
  late TransferRepository transfer;
  late String project;

  setUp(() async {
    db = memoryDb();
    backend = MemoryBackend();
    secrets = SecretStore(backend);
    await secrets.load();
    repo = WorkspaceRepository(db, secrets);
    envs = EnvironmentRepository(db, secrets);
    transfer = TransferRepository(db, ProjectRepository(db, secrets), repo, envs);
    project = await repo.ensureDefaultProject();
  });
  tearDown(() => db.close());

  Future<String> dump() async {
    final out = StringBuffer();
    for (final table in ['requests', 'variables', 'collections', 'environments']) {
      for (final row in await db.customSelect('SELECT * FROM $table').get()) {
        out.writeln(row.data.values.join('|'));
      }
    }
    return out.toString();
  }

  test('Postman import writes folders, requests, auth and variables; secrets go to the keychain', () async {
    final result = await transfer.apply(importText(fixture('postman_v21.json')), ImportTarget.project(project));
    expect(result.requests, 6);
    final tree = await repo.watchTree(project).first;
    final acme = tree.folders.single;
    expect(acme.collection.name, 'Acme API');
    expect(acme.folders.single.collection.name, 'Users');
    expect(acme.requests.map((r) => r.name), ['Upload', 'Login', 'Search']);
    expect(await envs.folderAuth(acme.collection.id), const BearerAuth(token: '{{access_token}}'));
    final vars = await envs.variables(VarScope.collection, acme.collection.id);
    expect(vars.firstWhere((v) => v.key == 'access_token').value, 'tok-secret-1234');
    expect(await dump(), isNot(contains('tok-secret-1234')));
    expect(backend.values.values.any((v) => v.contains('tok-secret-1234')), isTrue);
    final list = await repo.loadRequest(acme.folders.single.requests.first.id);
    expect(list!.extras[postmanEventsKey], isNotNull, reason: 'scripts kept with the request');
  });

  test('importing twice gives a second copy with a numbered name', () async {
    final bundle = importText(fixture('postman_v20.json'));
    await transfer.apply(bundle, ImportTarget.project(project));
    await transfer.apply(bundle, ImportTarget.project(project));
    final tree = await repo.watchTree(project).first;
    expect(tree.folders.map((f) => f.collection.name), ['Legacy', 'Legacy (2)']);
  });

  test('OpenAPI into a new project: environments with base_url and empty secrets', () async {
    final result = await transfer.apply(importText(fixture('openapi_30.yaml')), const ImportTarget.newProject('Pets'));
    expect(result.projectId, isNot(project));
    final list = await envs.watchEnvironments(result.projectId).first;
    expect(list.map((e) => e.environment.name), ['Production', 'staging.petstore.dev']);
    final prod = await envs.variables(VarScope.environment, list.first.environment.id);
    expect(prod.first.value, 'https://eu.petstore.dev/v1');
    expect(prod.where((v) => v.secret).map((v) => v.key), containsAll(['token', 'api_key']));
  });

  test('environment import: unique name, secrets in the keychain', () async {
    await envs.createEnvironment(project, 'Staging');
    await transfer.apply(importText(fixture('postman_env.json')), ImportTarget.project(project));
    final list = await envs.watchEnvironments(project).first;
    expect(list.map((e) => e.environment.name), ['Staging', 'Staging (2)']);
    expect(await dump(), isNot(contains('stg-secret-9999')));
  });

  test('a failing secret write rolls the whole import back', () async {
    backend.fail = true;
    await expectLater(
      transfer.apply(importText(fixture('postman_v21.json')), const ImportTarget.newProject('X')),
      throwsA(isA<SecretStoreUnavailable>()),
    );
    expect((await repo.watchTree(project).first).folders, isEmpty);
    expect(await db.select(db.projects).get(), hasLength(1));
  });

  test('export a project to Reqly and back into another project, with and without secrets', () async {
    await transfer.apply(importText(fixture('postman_v21.json')), ImportTarget.project(project));
    final dev = await envs.createEnvironment(project, 'Dev');
    await envs.saveVariables(VarScope.environment, dev, [Variable(key: 't', value: 'env-secret-1', secret: true)]);
    await envs.saveVariables(VarScope.global, project, [Variable(key: 'g', value: 'global')]);
    final bundle = await transfer.exportProject(project);
    expect(bundle.secretCount, 2);
    final plain = ReqlyExporter.export(bundle);
    expect(plain, isNot(contains('env-secret-1')));
    expect(plain, isNot(contains('tok-secret-1234')));
    final full = ReqlyExporter.export(bundle, includeSecrets: true);
    expect(full, contains('env-secret-1'));

    final back = await transfer.apply(importText(full), const ImportTarget.newProject('Copy'));
    final tree = await repo.watchTree(back.projectId).first;
    expect(tree.folders.single.collection.name, 'Acme API');
    expect(back.requests, 6);
    final copyEnv = (await envs.watchEnvironments(back.projectId).first).single;
    expect((await envs.variables(VarScope.environment, copyEnv.environment.id)).single.value, 'env-secret-1');
    expect((await envs.variables(VarScope.global, back.projectId)).single.key, 'g');
  });

  test('export one folder as a Postman collection', () async {
    await transfer.apply(importText(fixture('postman_v21.json')), ImportTarget.project(project));
    final users = (await repo.watchTree(project).first).folders.single.folders.single;
    final bundle = await transfer.exportFolder(project, users.collection.id);
    final postman = importText(PostmanCollectionExporter.export(bundle));
    expect(postman.folders.single.name, 'Users');
    expect(postman.requestCount, 3);
  });
}
