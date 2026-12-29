import 'package:flutter_test/flutter_test.dart';
import 'package:vaulton/core/models.dart';
import 'package:vaulton/features/auth/login_page.dart';

import '../../support/test_harness.dart';

class _PasskeyApi extends FakeVaulton {
  int loginOptionsCalls = 0;

  @override
  Future<Json> passkeyLoginOptions({String? userName}) async {
    loginOptionsCalls++;
    return const {'challengeId': 'c', 'challenge': 'ch'};
  }
}

void main() {
  testWidgets('passkey sign-in requires a server address', (tester) async {
    final api = _PasskeyApi();
    await tester.pumpWidget(await pumpTestApp(const LoginPage(), api: api));
    await tester.pump();

    expect(find.text('Sign In with Passkey'), findsOneWidget);
    await tester.tap(find.text('Sign In with Passkey'));
    await tester.pump();

    expect(find.text('Enter your server address first.'), findsOneWidget);
    expect(api.loginOptionsCalls, 0);
  });
}
