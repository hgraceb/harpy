import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:harpy/components/components.dart';
import 'package:harpy/core/core.dart';
import 'package:harpy/demo/demo_world.dart';

final loginProvider = Provider(
  _Login.new,
  name: 'LoginProvider',
);

class _Login {
  const _Login(this._ref);

  final Ref _ref;

  Future<void> login() async {
    _ref.read(authenticationStateProvider.notifier).state =
        const AuthenticationState.awaitingAuthentication();
    _ref.read(authPreferencesProvider.notifier).setAuth(
          token: 'demo',
          secret: 'demo',
          userId: demoUserId,
        );

    await _ref
        .read(authenticationProvider)
        .onLogin(_ref.read(authPreferencesProvider));

    final router = _ref.read(routerProvider);
    if (!_ref.read(authenticationStateProvider).isAuthenticated) {
      router.goNamed(LoginPage.name);
    } else if (_ref.read(setupPreferencesProvider).performedSetup) {
      router.goNamed(HomePage.name, queryParams: {'transition': 'fade'});
    } else {
      router.goNamed(SetupPage.name);
    }
  }
}
