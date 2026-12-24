-- The coins each unconfirmed transaction of an Electrum wallet spends. An
-- index forgets a replaced transaction, so these name what took its place.
CREATE TABLE electrum_spends (
    network   TEXT    NOT NULL,
    wallet_id TEXT    NOT NULL,
    txid      TEXT    NOT NULL,
    prev_txid TEXT    NOT NULL,
    prev_vout INTEGER NOT NULL,
    PRIMARY KEY (network, wallet_id, txid, prev_txid, prev_vout)
);
