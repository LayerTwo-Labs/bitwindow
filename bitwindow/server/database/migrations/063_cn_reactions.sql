-- CoinNews reactions (spec §8). A total is the sum of the fees of one emoji on one item.
CREATE TABLE cn_reactions (
    item_id   BLOB(12) PRIMARY KEY REFERENCES cn_items(item_id),
    parent_id BLOB(12) NOT NULL,
    emoji     TEXT     NOT NULL
);
CREATE INDEX idx_cn_reactions_parent ON cn_reactions (parent_id);
