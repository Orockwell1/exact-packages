import { describe, expect, test } from 'bun:test';
import { entitlementPayload, type SignedTransaction } from '../index';

const transaction: SignedTransaction = {
  transactionId: '123', originalTransactionId: '456', productId: 'premium.monthly',
  signedTransactionInfo: 'eyJhbGciOiJFUzI1NiJ9.payload.signature',
  revoked: false, upgraded: false,
};

describe('entitlement payload', () => {
  test('preserves the original Apple JWS and transaction identifiers', () => {
    expect(entitlementPayload(transaction)).toEqual({
      transactionId: '123', originalTransactionId: '456',
      productId: 'premium.monthly', signedTransactionInfo: transaction.signedTransactionInfo,
    });
  });
  test('rejects missing or empty signatures rather than reporting verified access', () => {
    for (const value of ['', null, undefined]) {
      expect(() => entitlementPayload({ ...transaction, signedTransactionInfo: value as unknown as string })).toThrow();
    }
  });
});
