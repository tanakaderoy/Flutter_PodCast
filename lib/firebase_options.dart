// Firebase client configuration, written by hand from the platform config
// files (no FlutterFire CLI). These values identify the Firebase project and
// are not secrets; access is enforced by Firestore security rules.
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Build flavor, set by CI with `--dart-define=FLAVOR=preview`.
const kFlavor = String.fromEnvironment('FLAVOR', defaultValue: 'prod');
const kIsPreview = kFlavor == 'preview';

abstract final class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) throw UnsupportedError('Firebase is not configured for web');
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => kIsPreview ? androidPreview : android,
      TargetPlatform.iOS => ios,
      _ => throw UnsupportedError(
        'Firebase is not configured for $defaultTargetPlatform',
      ),
    };
  }

  static const _apiKeyAndroid = 'AIzaSyCiks4REO933LP2lE50RifpX41h0uRxJlU';
  static const _senderId = '127046827865';
  static const _projectId = 'podcast-94ce0';
  static const _bucket = 'podcast-94ce0.firebasestorage.app';

  static const android = FirebaseOptions(
    apiKey: _apiKeyAndroid,
    appId: '1:127046827865:android:989bae456ff1ce49a29648',
    messagingSenderId: _senderId,
    projectId: _projectId,
    storageBucket: _bucket,
  );

  /// The separately installable preview app (`.preview` application id).
  static const androidPreview = FirebaseOptions(
    apiKey: _apiKeyAndroid,
    appId: '1:127046827865:android:67398d8bc7e4ad1aa29648',
    messagingSenderId: _senderId,
    projectId: _projectId,
    storageBucket: _bucket,
  );

  static const ios = FirebaseOptions(
    apiKey: 'AIzaSyBmw4kGatHzN5P4cbfqQaJc3RuBORnMmlA',
    appId: '1:127046827865:ios:9d572330b75aa569a29648',
    messagingSenderId: _senderId,
    projectId: _projectId,
    storageBucket: _bucket,
    iosClientId: '127046827865-gcr82940lac01kveet215md6tgpp9ao5.apps.googleusercontent.com',
    iosBundleId: 'com.mazivanhanga.tanaka.podCastApp',
  );
}
