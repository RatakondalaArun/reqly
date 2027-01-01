import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reqly_core/reqly_core.dart';

import '../../data/repositories/environment_repository.dart' show VarScope;
import '../../data/secrets/secret_store.dart';
import '../../state/providers.dart';
import '../../state/tabs_controller.dart';

/// Where a new variable can be added from its card.
sealed class VariableTarget {
  const VariableTarget(this.label);

  final String label;
}

class EnvironmentTarget extends VariableTarget {
  const EnvironmentTarget(this.environmentId, super.label);

  final String environmentId;
}

class FolderTarget extends VariableTarget {
  const FolderTarget(this.folderId, super.label);

  final String folderId;
}

class GlobalTarget extends VariableTarget {
  const GlobalTarget(this.projectId) : super('Global');

  final String projectId;
}

class RequestTarget extends VariableTarget {
  const RequestTarget() : super('This request');
}

/// Changing and adding variables from where they are used (the card on a
/// `{{name}}`). Each returns the line the card shows: what happened, or what
/// went wrong and what to do.
abstract final class VariableActions {
  static const _keychainError =
      'Could not save: the system keychain is locked or unavailable. Unlock it, then try again.';

  /// Where [tabId]'s request can add a variable: the active environment, the
  /// request's folder, globals and the request itself.
  static List<VariableTarget> targets(WidgetRef ref, String tabId) {
    final tab = ref.read(tabsProvider).tabs.where((t) => t.id == tabId).firstOrNull;
    final env = ref.read(activeEnvironmentProvider);
    final folderId = tab?.spec.collectionId;
    final folder = folderId == null
        ? null
        : ref.read(workspaceTreeProvider).value?.flatFolders.where((f) => f.$1.id == folderId).firstOrNull?.$1;
    return [
      if (env != null) EnvironmentTarget(env.environment.id, env.environment.name),
      if (folder != null) FolderTarget(folder.id, 'Folder ${folder.name}'),
      GlobalTarget(ref.read(projectIdProvider)),
      const RequestTarget(),
    ];
  }

  /// Sets [name] to [value] in [scope], where it is defined. A request scope
  /// changes the open tab; the others are saved at once.
  static Future<String> setValue(
    WidgetRef ref, {
    required String tabId,
    required VariableScope scope,
    required String name,
    required String value,
    required String scopeLabel,
  }) async {
    List<Variable> replace(List<Variable> vars) {
      final at = vars.indexWhere((v) => v.enabled && v.key.trim() == name);
      if (at < 0) return [...vars, Variable(id: newId(), key: name, value: value)];
      return [...vars]..[at] = vars[at].copyWith(value: value);
    }

    if (scope.kind == ScopeKind.local) {
      ref.read(tabsProvider.notifier).updateSpec(tabId, (s) => s.copyWith(variables: replace(s.variables)));
      return 'Saved to this request.';
    }
    final (kind, id) = switch (scope.kind) {
      ScopeKind.environment => (VarScope.environment, scope.id),
      ScopeKind.collection => (VarScope.collection, scope.id),
      ScopeKind.global => (VarScope.global, scope.id ?? ref.read(projectIdProvider)),
      ScopeKind.local => throw StateError('handled above'),
    };
    if (id == null) return 'Could not save: this scope has no stored place. Change it in its editor.';
    return _write(ref, kind, id, replace, 'Saved to $scopeLabel.');
  }

  /// Adds [name] = [value] to [target].
  static Future<String> add(
    WidgetRef ref, {
    required String tabId,
    required VariableTarget target,
    required String name,
    required String value,
  }) {
    List<Variable> append(List<Variable> vars) => [...vars, Variable(id: newId(), key: name, value: value)];
    switch (target) {
      case RequestTarget():
        ref.read(tabsProvider.notifier).updateSpec(tabId, (s) => s.copyWith(variables: append(s.variables)));
        return Future.value('Added to this request.');
      case EnvironmentTarget(:final environmentId):
        return _write(ref, VarScope.environment, environmentId, append, 'Added to ${target.label}.');
      case FolderTarget(:final folderId):
        return _write(ref, VarScope.collection, folderId, append, 'Added to ${target.label}.');
      case GlobalTarget(:final projectId):
        return _write(ref, VarScope.global, projectId, append, 'Added to Global.');
    }
  }

  static Future<String> _write(
    WidgetRef ref,
    VarScope kind,
    String id,
    List<Variable> Function(List<Variable>) change,
    String done,
  ) async {
    final repo = ref.read(environmentRepositoryProvider);
    try {
      await repo.saveVariables(kind, id, change(await repo.variables(kind, id)));
      return done;
    } on SecretStoreUnavailable {
      return _keychainError;
    } on Object catch (e) {
      return 'Could not save: $e. Try again, or change it in its editor.';
    }
  }
}
