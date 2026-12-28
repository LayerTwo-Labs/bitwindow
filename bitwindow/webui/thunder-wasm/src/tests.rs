use thunder_types::{
    Address, GetValue as _, Output, OutputContent, PointedOutput,
    authorization::{BatchVerificationContext, verify_authorized_transaction},
    transaction::OutPoint,
};

use crate::{
    Error, Input, Recipient, TransferRequest, WithdrawalRequest, build_and_sign_transfer_inner,
    build_and_sign_withdrawal_inner, derive_keys_inner, parse_address_inner,
};

/// BIP39 seed of "abandon abandon abandon abandon abandon abandon abandon
/// abandon abandon abandon abandon about", with an empty passphrase
const SEED_HEX: &str = "5eb00bbddcf069084889a8ab9155568165f5c453ccb85e70811aaed6f6da5fc19a5ac40b389cd370d086206dec8aa6c43daea6690f20ad3d8d48b2d2ce9e38e4";

/// Addresses of the node wallet `get_new_address` for indexes 1, 2 and 3
const NODE_WALLET_ADDRESSES: [&str; 3] = [
    "3HUkLrWpbvLCHwCtUmVhewwRxzBv",
    "2oc4iJyBmMLn9max1ceg3Qdjdm1g",
    "twB9xKaE8dQqNKbTMNaEWsBxonR",
];

fn seed() -> Vec<u8> {
    bitcoin::hex::FromHex::from_hex(SEED_HEX).unwrap()
}

fn utxo(address: Address, vout: u32, sats: u64) -> PointedOutput {
    PointedOutput {
        outpoint: OutPoint::Regular {
            txid: [1; 32].into(),
            vout,
        },
        output: Output {
            address,
            content: OutputContent::Value(bitcoin::Amount::from_sat(sats)),
        },
    }
}

fn verify(signed: &crate::SignedTransaction) -> anyhow::Result<()> {
    let json = serde_json::to_string(signed)?;
    let parsed: crate::SignedTransaction = serde_json::from_str(&json)?;
    anyhow::ensure!(parsed.transaction.transaction.txid() == signed.txid);
    let ctxt = BatchVerificationContext::new(&mut rand::rng());
    verify_authorized_transaction(&ctxt, &parsed.transaction)?;
    Ok(())
}

#[test]
fn derive_keys_matches_node_wallet() -> anyhow::Result<()> {
    for (index, expected) in (1..).zip(NODE_WALLET_ADDRESSES) {
        let keys = derive_keys_inner(&seed(), index)?;
        anyhow::ensure!(keys.address.as_base58() == expected);
    }
    Ok(())
}

#[test]
fn derive_keys_rejects_short_seed() {
    assert!(matches!(
        derive_keys_inner(&[0; 32], 1),
        Err(Error::SeedLength(32))
    ));
}

#[test]
fn transfer_is_signed_with_change() -> anyhow::Result<()> {
    let seed = seed();
    let own = derive_keys_inner(&seed, 1)?.address;
    let own_2 = derive_keys_inner(&seed, 2)?.address;
    let change = derive_keys_inner(&seed, 3)?.address;
    let dest = Address([9; 20]);
    let signed = build_and_sign_transfer_inner(
        &seed,
        TransferRequest {
            inputs: vec![
                Input {
                    utxo: utxo(own, 0, 6_000),
                    key_index: 1,
                },
                Input {
                    utxo: utxo(own_2, 1, 5_000),
                    key_index: 2,
                },
            ],
            recipients: vec![Recipient {
                address: dest,
                value_sats: 10_000,
            }],
            fee_sats: 300,
            change_address: change,
        },
    )?;
    verify(&signed)?;
    let outputs = &signed.transaction.transaction.outputs.0;
    anyhow::ensure!(outputs.len() == 2);
    anyhow::ensure!(outputs[0].address == dest);
    anyhow::ensure!(outputs[0].get_value().to_sat() == 10_000);
    anyhow::ensure!(outputs[1].address == change);
    anyhow::ensure!(outputs[1].get_value().to_sat() == 700);
    Ok(())
}

#[test]
fn transfer_rejects_wrong_key_index() -> anyhow::Result<()> {
    let seed = seed();
    let own = derive_keys_inner(&seed, 1)?.address;
    let res = build_and_sign_transfer_inner(
        &seed,
        TransferRequest {
            inputs: vec![Input {
                utxo: utxo(own, 0, 6_000),
                key_index: 2,
            }],
            recipients: vec![Recipient {
                address: own,
                value_sats: 1_000,
            }],
            fee_sats: 300,
            change_address: own,
        },
    );
    anyhow::ensure!(matches!(res, Err(Error::Authorization(_))));
    Ok(())
}

#[test]
fn transfer_rejects_insufficient_inputs() -> anyhow::Result<()> {
    let seed = seed();
    let own = derive_keys_inner(&seed, 1)?.address;
    let res = build_and_sign_transfer_inner(
        &seed,
        TransferRequest {
            inputs: vec![Input {
                utxo: utxo(own, 0, 1_000),
                key_index: 1,
            }],
            recipients: vec![Recipient {
                address: own,
                value_sats: 1_000,
            }],
            fee_sats: 1,
            change_address: own,
        },
    );
    anyhow::ensure!(matches!(
        res,
        Err(Error::InsufficientInputs {
            inputs_sats: 1_000,
            needed_sats: 1_001
        })
    ));
    Ok(())
}

#[test]
fn withdrawal_is_signed() -> anyhow::Result<()> {
    let seed = seed();
    let own = derive_keys_inner(&seed, 1)?.address;
    let change = derive_keys_inner(&seed, 2)?.address;
    let mainchain_address = "bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080";
    let signed = build_and_sign_withdrawal_inner(
        &seed,
        WithdrawalRequest {
            inputs: vec![Input {
                utxo: utxo(own, 0, 10_000),
                key_index: 1,
            }],
            mainchain_address: mainchain_address.parse()?,
            amount_sats: 5_000,
            fee_sats: 100,
            mainchain_fee_sats: 1_000,
            change_address: change,
        },
    )?;
    verify(&signed)?;
    let outputs = &signed.transaction.transaction.outputs.0;
    anyhow::ensure!(outputs.len() == 2);
    match &outputs[0].content {
        OutputContent::Withdrawal {
            value,
            main_fee,
            main_address,
        } => {
            anyhow::ensure!(value.to_sat() == 5_000);
            anyhow::ensure!(main_fee.to_sat() == 1_000);
            anyhow::ensure!(main_address.assume_checked_ref().to_string() == mainchain_address);
        }
        OutputContent::Value(_) => anyhow::bail!("expected a withdrawal"),
    }
    anyhow::ensure!(outputs[1].get_value().to_sat() == 3_900);
    Ok(())
}

#[test]
fn parse_address_accepts_both_forms() -> anyhow::Result<()> {
    let address = derive_keys_inner(&seed(), 1)?.address;
    let deposit = address.format_for_deposit();
    anyhow::ensure!(parse_address_inner(&deposit)? == address);
    anyhow::ensure!(parse_address_inner(&address.as_base58())? == address);
    let mut bad_checksum = deposit.clone();
    let last = bad_checksum.pop().unwrap();
    bad_checksum.push(if last == '0' { '1' } else { '0' });
    anyhow::ensure!(matches!(
        parse_address_inner(&bad_checksum),
        Err(Error::DepositAddressChecksum)
    ));
    Ok(())
}
