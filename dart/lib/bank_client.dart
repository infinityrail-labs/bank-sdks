/// A client for the bank platform API, for Dart and Flutter.
///
///     final bank = BankClient('bk_test_...', baseUrl: 'https://api.example.com');
///     final customer = await bank.createCustomer('user-42', 'Asha Rao');
///     final account = await bank.createAccount(customer['id'] as String, 'INR');
///     await bank.sandboxFund(account['id'] as String, 100000);          // test mode only
///     final payout = await bank.createPayout(account['id'] as String, 25000, 'upi',
///         {'vpa': 'asha@okbank'}, idempotencyKey: 'order-1001');
///
/// Use it from YOUR SERVER. An API key must never be shipped inside a mobile app.
/// Retrying is safe: a payout or collection with the same idempotency key is never made twice.
/// Money is always an integer in the smallest unit (paise): 25000 = INR 250.00.
library;

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// The API refused a request. [status] is the HTTP status, [reason] the explanation.
class BankError implements Exception {
  BankError(this.status, this.reason);
  final int status;
  final String reason;

  @override
  String toString() => 'BankError($status): $reason';
}

typedef Json = Map<String, dynamic>;

class BankClient {
  BankClient(
    this.apiKey, {
    this.baseUrl = 'http://127.0.0.1:8080',
    http.Client? client,
    this.retries = 3,
    this.timeout = const Duration(seconds: 30),
  }) : _http = client ?? http.Client();

  final String apiKey;
  final String baseUrl;
  final int retries;
  final Duration timeout;
  final http.Client _http;

  void close() => _http.close();

  Uri _uri(String path) => Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}$path');

  Future<dynamic> _request(
    String method,
    String path, {
    Object? body,
    Map<String, String> headers = const {},
    bool retry = false,
  }) async {
    final attempts = retry ? retries : 1;
    for (var attempt = 0; attempt < attempts; attempt++) {
      final last = attempt + 1 >= attempts;
      http.Response response;
      try {
        final request = http.Request(method, _uri(path))
          ..headers.addAll({'Authorization': 'Bearer $apiKey', 'Content-Type': 'application/json', ...headers});
        if (body != null) request.body = jsonEncode(body);
        response = await http.Response.fromStream(await _http.send(request).timeout(timeout));
      } on Object {
        if (!last) {
          await Future<void>.delayed(Duration(milliseconds: 500 * (1 << attempt)));
          continue;
        }
        rethrow;
      }
      dynamic data;
      try {
        data = response.body.isEmpty ? null : jsonDecode(response.body);
      } on FormatException {
        data = response.body;
      }
      if (response.statusCode >= 200 && response.statusCode < 300) return data;
      if (response.statusCode >= 500 && !last) {
        await Future<void>.delayed(Duration(milliseconds: 500 * (1 << attempt)));
        continue;
      }
      throw BankError(response.statusCode, data is Map ? '${data['error']}' : '${response.reasonPhrase}');
    }
    throw StateError('unreachable');
  }

  Future<Json> _object(Future<dynamic> call) async => (await call) as Json;
  Future<List<Json>> _list(Future<dynamic> call) async => ((await call) as List).cast<Json>();
  String _page(int limit, int? before) => '?limit=$limit${before == null ? '' : '&before=$before'}';

  // ---- who am I ----
  Future<Json> me() => _object(_request('GET', '/v1/me'));
  Future<String> webhookSecret() async => (await _object(_request('GET', '/v1/webhook-secret')))['secret'] as String;

  // ---- customers and accounts ----
  Future<Json> createCustomer(String externalRef, String name) =>
      _object(_request('POST', '/v1/customers', body: {'external_ref': externalRef, 'name': name}));
  Future<Json> findCustomer(String externalRef) =>
      _object(_request('GET', '/v1/customers?external_ref=${Uri.encodeQueryComponent(externalRef)}'));
  Future<List<Json>> listCustomers({int limit = 50, int? before}) =>
      _list(_request('GET', '/v1/customers${_page(limit, before)}'));
  Future<Json> setKyc(String customerId, String status) =>
      _object(_request('POST', '/v1/customers/$customerId/kyc', body: {'status': status}));
  /// A daily cap across ALL of the customer's accounts of one currency (minor units). null removes it.
  Future<Json> setCustomerLimit(String customerId, int? dailyLimitMinor) => _object(
      _request('PUT', '/v1/customers/$customerId/limits', body: {'daily_limit_minor': dailyLimitMinor}));
  Future<Json> createAccount(String customerId, String currency, {String? label}) =>
      _object(_request('POST', '/v1/customers/$customerId/accounts', body: {'currency': currency, 'label': label}));
  Future<Json> getAccount(String accountId) => _object(_request('GET', '/v1/accounts/$accountId'));
  Future<List<Json>> listAccounts({int limit = 50, int? before}) =>
      _list(_request('GET', '/v1/accounts${_page(limit, before)}'));
  Future<Json> transactions(String accountId, {int limit = 50, int? before}) =>
      _object(_request('GET', '/v1/accounts/$accountId/transactions${_page(limit, before)}'));
  Future<Json> transfer(String from, String to, int amountMinor, {String? idempotencyKey}) => _object(_request(
        'POST',
        '/v1/transfers',
        body: {'from': from, 'to': to, 'amount_minor': amountMinor, 'idempotency_key': idempotencyKey},
        retry: idempotencyKey != null,
      ));

  // ---- account controls ----
  Future<Json> freezeAccount(String accountId, {String reason = ''}) =>
      _object(_request('POST', '/v1/accounts/$accountId/freeze', body: {'reason': reason}));
  Future<Json> unfreezeAccount(String accountId) =>
      _object(_request('POST', '/v1/accounts/$accountId/unfreeze', body: <String, dynamic>{}));
  Future<Json> setLimits(String accountId, {int? perTxnLimitMinor, int? dailyLimitMinor}) => _object(_request(
        'PUT',
        '/v1/accounts/$accountId/limits',
        body: {'per_txn_limit_minor': perTxnLimitMinor, 'daily_limit_minor': dailyLimitMinor},
      ));
  Future<Json> closeAccount(String accountId) =>
      _object(_request('POST', '/v1/accounts/$accountId/close', body: <String, dynamic>{}));

  // ---- money through the rails ----
  /// Pass your own [idempotencyKey] (for example your order id) so a retry after a crash is safe.
  Future<Json> createPayout(String accountId, int amountMinor, String rail, Json destination,
          {required String idempotencyKey}) =>
      _object(_request(
        'POST',
        '/v1/payouts',
        body: {'account_id': accountId, 'amount_minor': amountMinor, 'rail': rail, 'destination': destination},
        headers: {'Idempotency-Key': idempotencyKey},
        retry: true,
      ));
  Future<Json> getPayout(String id) => _object(_request('GET', '/v1/payouts/$id'));
  Future<List<Json>> listPayouts({int limit = 50}) => _list(_request('GET', '/v1/payouts?limit=$limit'));
  Future<Json> createCollection(String accountId, int amountMinor, String payerVpa, {required String idempotencyKey}) =>
      _object(_request(
        'POST',
        '/v1/collections',
        body: {'account_id': accountId, 'amount_minor': amountMinor, 'payer_vpa': payerVpa},
        headers: {'Idempotency-Key': idempotencyKey},
        retry: true,
      ));
  Future<Json> getCollection(String id) => _object(_request('GET', '/v1/collections/$id'));
  Future<List<Json>> listCollections({int limit = 50}) => _list(_request('GET', '/v1/collections?limit=$limit'));

  // ---- fees and events ----
  Future<Json> feeSchedule() => _object(_request('GET', '/v1/fees'));
  Future<Json> quoteFee(String rail, int amountMinor) =>
      _object(_request('GET', '/v1/fees/quote?rail=$rail&amount_minor=$amountMinor'));
  Future<List<Json>> billing({int? from, int? to}) {
    final query = [if (from != null) 'from=$from', if (to != null) 'to=$to'].join('&');
    return _list(_request('GET', '/v1/billing${query.isEmpty ? '' : '?$query'}'));
  }

  Future<List<Json>> events({int limit = 50, int? before}) => _list(_request('GET', '/v1/events${_page(limit, before)}'));

  // ---- sandbox (test keys only) ----
  Future<void> sandboxFund(String accountId, int amountMinor) async {
    await _request('POST', '/v1/sandbox/accounts/$accountId/fund', body: {'amount_minor': amountMinor});
  }

  Future<Json> sandboxFinishPayout(String id, {bool success = true}) =>
      _object(_request('POST', '/v1/sandbox/payouts/$id/${success ? 'settle' : 'fail'}', body: <String, dynamic>{}));
  Future<Json> sandboxFinishCollection(String id, {bool success = true}) => _object(
      _request('POST', '/v1/sandbox/collections/$id/${success ? 'succeed' : 'fail'}', body: <String, dynamic>{}));
}

/// Check that a webhook really is from the bank. Pass the RAW request body (bytes), before parsing it:
///
///     if (!verifyWebhook(secret, request.headers['x-bank-signature'] ?? '', rawBytes)) return 400;
bool verifyWebhook(String secret, String signatureHeader, List<int> rawBody, {int tolerance = 300, DateTime? now}) {
  int? timestamp;
  String? signature;
  for (final part in signatureHeader.split(',')) {
    final i = part.indexOf('=');
    if (i < 0) continue;
    final key = part.substring(0, i).trim();
    final value = part.substring(i + 1).trim();
    if (key == 't') timestamp = int.tryParse(value);
    if (key == 'v1') signature = value;
  }
  if (timestamp == null || signature == null) return false;
  final seconds = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
  if ((seconds - timestamp).abs() > tolerance) return false;
  final mac = Hmac(sha256, utf8.encode(secret)).convert([...utf8.encode('$timestamp.'), ...rawBody]).toString();
  // Compare without stopping at the first difference.
  if (mac.length != signature.length) return false;
  var diff = 0;
  for (var i = 0; i < mac.length; i++) {
    diff |= mac.codeUnitAt(i) ^ signature.codeUnitAt(i);
  }
  return diff == 0;
}
