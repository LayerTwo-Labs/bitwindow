-- An index forgets a transaction that its mempool drops. These tables keep
-- what an Electrum wallet sent, and when the wallet first saw each
-- unconfirmed transaction, so a restart or a dropped send changes neither.
CREATE TABLE electrum_sent (
    network   TEXT NOT NULL,
    wallet_id TEXT NOT NULL,
    txid      TEXT NOT NULL,
    raw       TEXT NOT NULL,
    tx        TEXT NOT NULL,
    PRIMARY KEY (network, wallet_id, txid)
);

CREATE TABLE electrum_seen (
    network   TEXT    NOT NULL,
    wallet_id TEXT    NOT NULL,
    txid      TEXT    NOT NULL,
    seen_at   INTEGER NOT NULL,
    PRIMARY KEY (network, wallet_id, txid)
);
