import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../constants/constants.dart';
import 'api_service.dart';

/// Native Google Sign-In, then exchanges id_token with the Agrify API.
class GoogleAuthService {
  GoogleAuthService._();

  static GoogleSignIn? _googleSignIn;

  static GoogleSignIn get instance {
    _googleSignIn ??= GoogleSignIn(
      scopes: const [
        'email',
        'profile',
      ],
      serverClientId: AppConfig.googleWebClientId,
    );

    return _googleSignIn!;
  }

  static Future<Map<String, dynamic>> signInWithGoogle() async {
    try {
      final account = await instance.signIn();

      if (account == null) {
        return {
          'success': false,
          'cancelled': true,
          'message': 'Sign-in cancelled',
          'data': null,
        };
      }

      final auth = await account.authentication;
      final idToken = auth.idToken;

      if (idToken == null || idToken.isEmpty) {
        return {
          'success': false,
          'message':
              'No ID token from Google. Set GOOGLE_WEB_CLIENT_ID to your Web OAuth client (same as Laravel GOOGLE_CLIENT_ID).',
          'data': null,
        };
      }

      return await ApiService.signInWithGoogleIdToken(idToken);
    } catch (e) {
      final message = e is PlatformException &&
              e.code == GoogleSignIn.kNetworkError
          ? 'Could not connect to Google. Check your internet connection and try again.'
          : 'Google sign-in failed: $e';
      return {
        'success': false,
        'message': message,
        'data': null,
      };
    }
  }

  static Future<void> signOutFromGoogle() async {
    try {
      await instance.signOut();
    } catch (e) {
      print('Google sign-out error: $e');
    }
  }
}
