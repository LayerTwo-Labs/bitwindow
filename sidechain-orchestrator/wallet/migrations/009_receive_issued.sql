-- The receive index a user issued by hand. A scan rewrites the address rows,
-- so this table keeps the address that the Receive page shows.
CREATE TABLE electrum_issued (
    network   TEXT    NOT NULL,
    wallet_id TEXT    NOT NULL,
    kind      TEXT    NOT NULL,
    idx       INTEGER NOT NULL,
    PRIMARY KEY (network, wallet_id, kind)
);
