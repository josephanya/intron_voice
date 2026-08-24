/// Supplies bearer tokens for authenticated Intron Voice requests.
abstract interface class IntronTokenProvider {
  /// Resolves the token that should be used for the next request.
  Future<String> resolveToken();
}
