import 'package:agriconnect/services/google_auth_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('plugins.flutter.io/google_sign_in');

  test('explains a Google network failure and allows retrying', () async {
    dotenv.testLoad(
        fileInput: 'GOOGLE_WEB_CLIENT_ID=test.apps.googleusercontent.com');
    addTearDown(dotenv.clean);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    var signInAttempts = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'init') return null;
      expect(call.method, 'signIn');
      signInAttempts++;
      if (signInAttempts == 1) {
        throw PlatformException(
          code: GoogleSignIn.kNetworkError,
          message: 'com.google.android.gms.common.api.ApiException: 7:',
        );
      }
      throw PlatformException(code: GoogleSignIn.kSignInCanceledError);
    });

    final failed = await GoogleAuthService.signInWithGoogle();
    expect(failed['success'], isFalse);
    expect(failed['cancelled'], isNull);
    expect(
      failed['message'],
      'Could not connect to Google. Check your internet connection and try again.',
    );

    final retried = await GoogleAuthService.signInWithGoogle();
    expect(signInAttempts, 2);
    expect(retried['cancelled'], isTrue);
  });
}
