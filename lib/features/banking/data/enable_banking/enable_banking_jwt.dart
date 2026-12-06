import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';

/// Signs the RS256 JWT that authenticates every Enable Banking request.
///
/// Header `kid` = application id; claims `iss: enablebanking.com`,
/// `aud: api.enablebanking.com`, `iat`, `exp` (max 24 h; we use 1 h).
abstract final class EnableBankingJwt {
  static const lifetime = Duration(hours: 1);

  static String sign({required String applicationId, required String privateKeyPem, DateTime? now}) {
    final iat = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch ~/ 1000;
    final jwt = JWT(
      {'iss': 'enablebanking.com', 'aud': 'api.enablebanking.com', 'iat': iat, 'exp': iat + lifetime.inSeconds},
      header: {'kid': applicationId},
    );
    final RSAPrivateKey key;
    try {
      key = RSAPrivateKey(privateKeyPem.trim());
    } catch (_) {
      throw const FormatException('The Enable Banking private key is not a valid RSA PEM key.');
    }
    return jwt.sign(key, algorithm: JWTAlgorithm.RS256, noIssueAt: true);
  }
}
