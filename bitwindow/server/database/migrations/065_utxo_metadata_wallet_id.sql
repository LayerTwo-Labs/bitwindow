-- Coin labels and freezes belong to the wallet that set them. Rows from
-- before this column have no wallet, and every wallet keeps seeing them.
ALTER TABLE utxo_metadata ADD COLUMN wallet_id TEXT;
