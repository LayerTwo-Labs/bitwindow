CREATE TABLE consolidation_runs (
    id TEXT PRIMARY KEY,
    wallet_id TEXT NOT NULL,
    position INTEGER NOT NULL,
    status INTEGER NOT NULL,
    vbytes INTEGER NOT NULL,
    output_sats INTEGER NOT NULL,
    address TEXT NOT NULL,
    txid TEXT NOT NULL,
    error TEXT NOT NULL,
    coins_frozen INTEGER NOT NULL,
    UNIQUE (wallet_id, position)
);

CREATE TABLE consolidation_coins (
    run_id TEXT NOT NULL,
    outpoint TEXT NOT NULL,
    PRIMARY KEY (run_id, outpoint)
);
