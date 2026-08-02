import 'dart:async';

import 'package:http/http.dart' as http;

/// A USD rate read from sp-today.com.
class FetchedRate {
  const FetchedRate({
    required this.buyPivot,
    required this.sellPivot,
    required this.fetchedAt,
  });

  /// Buy and sell, in hundredths of a new lira.
  ///
  /// This is exactly the "قديمة" (old lira) figure the site publishes, because
  /// 100 old lira is 1 new lira — so the old-lira number *is* the value in
  /// hundredths of a new lira. Reading it avoids parsing decimals altogether.
  final int buyPivot;
  final int sellPivot;

  final DateTime fetchedAt;

  /// New lira per dollar, for display: 13225 -> "132.25".
  String get buyLabel => (buyPivot / 100).toStringAsFixed(2);
  String get sellLabel => (sellPivot / 100).toStringAsFixed(2);
}

class RateFetchException implements Exception {
  const RateFetchException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Fetches the USD → Syrian lira rate.
///
/// sp-today.com publishes a REST API but issues keys only on request, so this
/// reads the public page instead. That makes it inherently fragile: a layout
/// change breaks parsing. Every failure is therefore non-fatal — the ledger
/// never depends on this succeeding, and the last known rate stays in place.
class RateService {
  RateService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const source = 'sp-today.com';
  static const _url = 'https://sp-today.com/currency/us-dollar';
  static const _timeout = Duration(seconds: 15);

  Future<FetchedRate> fetchUsdRate() async {
    final http.Response response;
    try {
      response = await _client.get(
        Uri.parse(_url),
        headers: const {
          // Some hosts return a stripped page to unknown agents.
          'User-Agent':
              'Mozilla/5.0 (Android) daftar-hisabat/1.0 (+rate lookup)',
          'Accept-Language': 'ar',
        },
      ).timeout(_timeout);
    } on TimeoutException {
      throw const RateFetchException('انتهت مهلة الاتصال');
    } catch (_) {
      throw const RateFetchException('تعذر الاتصال بالإنترنت');
    }

    if (response.statusCode != 200) {
      throw RateFetchException('استجابة غير متوقعة (${response.statusCode})');
    }

    return parse(response.body, at: DateTime.now());
  }

  /// Extracts the buy and sell figures from the page.
  ///
  /// Separated from the network call so the parser can be exercised against a
  /// saved copy of the page without hitting the site.
  static FetchedRate parse(String html, {required DateTime at}) {
    final text = _stripTags(html);

    // Primary strategy: the site prints the old-lira value followed by the word
    // "قديمة", e.g. "13,225 قديمة". Those integers need no decimal handling.
    final oldLira = RegExp(r'([\d][\d,٬]*)\s*قديمة')
        .allMatches(text)
        .map((m) => _toInt(m.group(1)))
        .whereType<int>()
        .where((v) => v > 100) // filter stray small numbers
        .toList();

    if (oldLira.length >= 2) {
      final buy = oldLira[0];
      final sell = oldLira[1];
      return FetchedRate(
        buyPivot: buy <= sell ? buy : sell,
        sellPivot: buy <= sell ? sell : buy,
        fetchedAt: at,
      );
    }

    // Fallback: decimal new-lira figures such as "132.25", converted to
    // hundredths.
    final decimals = RegExp(r'(\d{1,4})[.,](\d{2})\b')
        .allMatches(text)
        .map((m) => int.parse(m.group(1)!) * 100 + int.parse(m.group(2)!))
        .where((v) => v >= 1000)
        .toList();

    if (decimals.length >= 2) {
      final buy = decimals[0];
      final sell = decimals[1];
      return FetchedRate(
        buyPivot: buy <= sell ? buy : sell,
        sellPivot: buy <= sell ? sell : buy,
        fetchedAt: at,
      );
    }
    if (decimals.length == 1) {
      return FetchedRate(
        buyPivot: decimals.first,
        sellPivot: decimals.first,
        fetchedAt: at,
      );
    }

    throw const RateFetchException('تعذّر قراءة السعر من الموقع');
  }

  static String _stripTags(String html) => html
      .replaceAll(RegExp(r'<script[^>]*>.*?</script>', dotAll: true), ' ')
      .replaceAll(RegExp(r'<style[^>]*>.*?</style>', dotAll: true), ' ')
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ');

  static int? _toInt(String? raw) {
    if (raw == null) return null;
    return int.tryParse(raw.replaceAll(RegExp(r'[,٬]'), ''));
  }

  void dispose() => _client.close();
}
