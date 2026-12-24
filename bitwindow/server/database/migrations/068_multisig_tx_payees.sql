CREATE TABLE IF NOT EXISTS multisig_tx_payees (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    transaction_id TEXT NOT NULL REFERENCES multisig_transactions(id) ON DELETE CASCADE,
    address TEXT NOT NULL,
    amount_sats INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_multisig_tx_payees_transaction ON multisig_tx_payees(transaction_id);
