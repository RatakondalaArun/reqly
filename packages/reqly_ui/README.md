# reqly_ui

Reqly's design system: colour and type tokens, a Material 3 theme, and the widgets the app is built from. It depends
on Flutter and `material_ui` only. It has no app state and does not know about requests or storage.

```dart
MaterialApp(theme: RqTheme.light(), darkTheme: RqTheme.dark(), themeMode: ThemeMode.system, ...);
final c = RqColors.of(context);   // tokens
```

Run `example/` to see every widget in both themes.
