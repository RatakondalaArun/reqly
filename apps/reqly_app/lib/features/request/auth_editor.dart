import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

enum _AuthKind { inherit, none, basic, bearer, apiKey }

/// Inherit / None / Basic / Bearer / API key, for requests and folders.
class AuthEditor extends StatelessWidget {
  const AuthEditor({super.key, required this.auth, required this.onChanged, this.inheritNote});

  final AuthConfig auth;
  final ValueChanged<AuthConfig> onChanged;

  /// Shown under the picker when Inherit is chosen.
  final Widget? inheritNote;

  @override
  Widget build(BuildContext context) {
    final t = RqText.of(context);
    final kind = switch (auth) {
      InheritAuth() => _AuthKind.inherit,
      NoAuth() => _AuthKind.none,
      BasicAuth() => _AuthKind.basic,
      BearerAuth() => _AuthKind.bearer,
      ApiKeyAuth() => _AuthKind.apiKey,
    };
    Widget field(String label, String value, ValueChanged<String> onChanged, {bool secret = false, String? hint}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: RqSpace.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RqSectionLabel(label),
              const SizedBox(height: RqSpace.s),
              _AuthField(value: value, onChanged: onChanged, secret: secret, hint: hint),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RqSegmented<_AuthKind>(
          semanticLabel: 'Auth type',
          segments: const [
            RqSegment(_AuthKind.inherit, 'Inherit'),
            RqSegment(_AuthKind.none, 'None'),
            RqSegment(_AuthKind.basic, 'Basic'),
            RqSegment(_AuthKind.bearer, 'Bearer'),
            RqSegment(_AuthKind.apiKey, 'API key'),
          ],
          value: kind,
          onChanged: (k) => onChanged(switch (k) {
            _AuthKind.inherit => const InheritAuth(),
            _AuthKind.none => const NoAuth(),
            _AuthKind.basic => const BasicAuth(username: '', password: ''),
            _AuthKind.bearer => const BearerAuth(token: ''),
            _AuthKind.apiKey => const ApiKeyAuth(name: 'X-API-Key', value: ''),
          }),
        ),
        const SizedBox(height: RqSpace.xl),
        ...switch (auth) {
          InheritAuth() => [
            inheritNote ?? Text('Uses the auth of the nearest folder that sets one.', style: t.caption),
          ],
          NoAuth() => [Text('No auth is sent.', style: t.caption)],
          BasicAuth(:final username, :final password) => [
            field('Username', username, (v) => onChanged(BasicAuth(username: v, password: password))),
            field('Password', password, (v) => onChanged(BasicAuth(username: username, password: v)), secret: true),
          ],
          BearerAuth(:final token, :final prefix) => [
            field(
              'Token',
              token,
              (v) => onChanged(BearerAuth(token: v, prefix: prefix)),
              secret: true,
              hint: '{{token}}',
            ),
            field('Prefix', prefix, (v) => onChanged(BearerAuth(token: token, prefix: v))),
          ],
          ApiKeyAuth(:final name, :final value, :final placement) => [
            field('Name', name, (v) => onChanged(ApiKeyAuth(name: v, value: value, placement: placement))),
            field(
              'Value',
              value,
              (v) => onChanged(ApiKeyAuth(name: name, value: v, placement: placement)),
              secret: true,
            ),
            RqSegmented<ApiKeyPlacement>(
              semanticLabel: 'Send API key in',
              segments: const [RqSegment(ApiKeyPlacement.header, 'Header'), RqSegment(ApiKeyPlacement.query, 'Query')],
              value: placement,
              onChanged: (p) => onChanged(ApiKeyAuth(name: name, value: value, placement: p)),
            ),
          ],
        },
      ],
    );
  }
}

class _AuthField extends StatefulWidget {
  const _AuthField({required this.value, required this.onChanged, this.secret = false, this.hint});

  final String value;
  final ValueChanged<String> onChanged;
  final bool secret;
  final String? hint;

  @override
  State<_AuthField> createState() => _AuthFieldState();
}

class _AuthFieldState extends State<_AuthField> {
  late final _c = RqVariableController(text: widget.value);
  late bool _hidden = widget.secret;

  @override
  void didUpdateWidget(_AuthField old) {
    super.didUpdateWidget(old);
    if (widget.value != _c.text) _c.text = widget.value;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 420,
    // The variable card, unless the value is hidden.
    child: RqVariableHover(controller: _c, enabled: !_hidden, child: _field()),
  );

  Widget _field() => RqTextField(
    controller: _c,
    mono: true,
    obscure: _hidden,
    hint: widget.hint,
    onChanged: widget.onChanged,
    suffix: widget.secret
        ? RqIconButton(
            icon: _hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
            tooltip: _hidden ? 'Show' : 'Hide',
            size: 26,
            onPressed: () => setState(() => _hidden = !_hidden),
          )
        : null,
  );
}
