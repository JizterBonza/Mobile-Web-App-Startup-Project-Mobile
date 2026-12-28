import 'package:flutter_dotenv/flutter_dotenv.dart';

class Url {
  static const _environmentKey = 'TEST_URL';

  static String getUrl() => dotenv.env[_environmentKey]!;

  static bool isProduction([String environmentKey = _environmentKey]) =>
      environmentKey == 'PROD_URL';
}
