import 'dart:convert';
import 'dart:io';

import 'package:bank_platform_client/bank_client.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

String sign(String secret, int t, String body) =>
    't=$t,v1=${Hmac(sha256, utf8.encode(secret)).convert(utf8.encode('$t.$body'))}';

void main() {
  test('webhook signatures: right secret, fresh, untouched body', () {
    const body = '{"type":"payout.settled"}';
    final header = sign('whsec', 1000, body);
    DateTime at(int s) => DateTime.fromMillisecondsSinceEpoch(s * 1000);
    expect(verifyWebhook('whsec', header, utf8.encode(body), now: at(1000)), isTrue);
    expect(verifyWebhook('whsec', header, utf8.encode(body), now: at(1299)), isTrue);
    expect(verifyWebhook('whsec', header, utf8.encode(body), now: at(1301)), isFalse, reason: 'replay');
    expect(verifyWebhook('whsec', header, utf8.encode('$body '), now: at(1000)), isFalse, reason: 'body changed');
    expect(verifyWebhook('other', header, utf8.encode(body), now: at(1000)), isFalse);
    for (final bad in ['', 'garbage', 't=1000']) {
      expect(verifyWebhook('whsec', bad, utf8.encode(body), now: at(1000)), isFalse);
    }
  });

  final key = Platform.environment['BANK_TEST_KEY'];
  final base = Platform.environment['BANK_BASE'] ?? 'http://127.0.0.1:8080';

  test('live: customers, accounts, payouts, freezing against a real server', () async {
    final bank = BankClient(key!, baseUrl: base);
    final ref = 'dart-${DateTime.now().millisecondsSinceEpoch}';
    expect((await bank.me())['livemode'], isFalse);

    final customer = await bank.createCustomer(ref, 'Dart Tester');
    expect((await bank.createCustomer(ref, 'Other'))['id'], customer['id']);
    final account = await bank.createAccount(customer['id'] as String, 'INR');
    final id = account['id'] as String;
    await bank.sandboxFund(id, 1000000);

    final ok = await bank.createPayout(id, 10000, 'upi', {'vpa': 'a@okbank'}, idempotencyKey: '$ref-1');
    expect(ok['status'], 'settled');
    final again = await bank.createPayout(id, 10000, 'upi', {'vpa': 'a@okbank'}, idempotencyKey: '$ref-1');
    expect(again['id'], ok['id']);
    final refused = await bank.createPayout(id, 10000, 'upi', {'vpa': 'a@fail'}, idempotencyKey: '$ref-2');
    expect(refused['status'], 'failed');

    await expectLater(
      bank.createPayout(id, 99999999, 'upi', {'vpa': 'a@okbank'}, idempotencyKey: '$ref-big'),
      throwsA(isA<BankError>().having((e) => e.status, 'status', 400)),
    );
    expect((await bank.freezeAccount(id, reason: 'sdk test'))['status'], 'frozen');
    await expectLater(
      bank.createPayout(id, 1000, 'upi', {'vpa': 'a@okbank'}, idempotencyKey: '$ref-3'),
      throwsA(isA<BankError>().having((e) => e.status, 'status', 403)),
    );
    expect((await bank.unfreezeAccount(id))['status'], 'active');
    expect((await bank.transactions(id, limit: 2))['transactions'], hasLength(2));
    expect(await bank.events(limit: 5), isNotEmpty);
    await expectLater(
      BankClient('bk_test_${'0' * 64}', baseUrl: base).me(),
      throwsA(isA<BankError>().having((e) => e.status, 'status', 401)),
    );
  }, skip: key == null ? 'set BANK_TEST_KEY to run the live test' : false);
}
