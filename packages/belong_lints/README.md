# belong_lints

Analyzer plugin for Belong-specific rules:

- `no_print_use_app_logger`
- `prefer_use_text_editing_controller`
- `prefer_use_focus_node` — `FocusNode()` in hook widgets or `State`
- `prefer_use_scroll_controller` — `ScrollController()` in hook widgets or `State`
- `prefer_use_page_controller` — `PageController()` in hook widgets or `State`
- `hooks_called_unconditionally` — `use*` hooks in branches, loops, `switch`, `try`/`catch`, closures, or after `return`. `HookBuilder.builder` and `HookConsumer.builder` are separate hook scopes.
- `prefer_hook_widget` — `State` classes that only hold simple fields or the common controllers
- `avoid_untyped_json_decode_cast` — `jsonDecode(...) as Map` / `as List`
- `avoid_linear_text_scaler_from_scale_one` — `TextScaler.linear(...scale(1)...)`
- `avoid_unsafe_string_initial` — `string[0]` and `substring(0, 1)` on `String`
- `avoid_widget_ref_after_await` — `WidgetRef` after `await` without `mounted` (not `Ref`)

Rules apply under `lib/`, same as the original two.

`prefer_hook_widget` leaves `State` in place when the class uses tickers,
`AutomaticKeepAliveClientMixin`, `WidgetsBindingObserver`, `didUpdateWidget`,
or `didChangeDependencies`.

## Deferred rules

- **Dot shorthands** ([#610](https://github.com/neiljaywarner/refuge/issues/610)): No custom lint yet. Use `dart analyze` and code review; adopt `const .all(...)` / `.circular(...)` where context types are clear.
- **Primary constructors** ([#609](https://github.com/neiljaywarner/refuge/issues/609)): Documented in `docs/wiki/CI-CD-FAQ.md`; optional lint later if the plugin API stays stable on our SDK pin.
