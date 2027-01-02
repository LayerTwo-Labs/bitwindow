use bitcoin::{
    Amount, OutPoint, ScriptBuf, Sequence, Transaction, TxIn, TxOut, Witness,
    absolute::LockTime,
    consensus::{deserialize, serialize},
    hashes::Hash as _,
    transaction::Version,
};
use prost::Message as _;
use thunder_types::{
    GetValue as _, OutputContent,
    authorization::{BatchVerificationContext, verify_authorized_transaction},
};

use crate::{
    Error, bitnames, coinnews, coinshift, connect,
    deposit::{self, Ctip, MAX_DESTINATION_LEN, Treasury, TreasuryOpcode},
    keys::{self, Account},
    l1, message,
    network::Network,
    proto::{WalletKind, WalletSeed, WalletView},
    thunder, truthcoin,
};

const MNEMONIC: &str =
    "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about";
const BAD_CHECKSUM_MNEMONIC: &str = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon";

/// Addresses of the Thunder node wallet `get_new_address` for key indexes 1, 2 and 3
const NODE_WALLET_ADDRESSES: [&str; 3] = [
    "3HUkLrWpbvLCHwCtUmVhewwRxzBv",
    "2oc4iJyBmMLn9max1ceg3Qdjdm1g",
    "twB9xKaE8dQqNKbTMNaEWsBxonR",
];

fn view(network: Network) -> WalletView {
    keys::wallet_view_from_seed(MNEMONIC, "", network, 3).unwrap()
}

fn account(network: Network) -> Account {
    Account::from_view(&view(network)).unwrap()
}

fn seed() -> keys::Seed {
    keys::seed_from_mnemonic(MNEMONIC, "").unwrap()
}

fn wallet_seed(mnemonic: &str) -> Vec<u8> {
    WalletSeed {
        mnemonic: mnemonic.to_owned(),
        passphrase: String::new(),
    }
    .encode_to_vec()
}

#[test]
fn bip84_vectors() -> anyhow::Result<()> {
    let ecash = account(Network::ECash);
    anyhow::ensure!(
        ecash.xpub_with_origin()
            == "[73c5da0a/84'/0'/0']xpub6CatWdiZiodmUeTDp8LT5or8nmbKNcuyvz7WyksVFkKB4RHwCD3XyuvPEbvqAQY3rAPshWcMLoP2fMFMKHPJ4ZeZXYVUhLv1VMrjPC7PW6V"
    );
    anyhow::ensure!(
        ecash.address(false, 0)?.to_string() == "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu"
    );
    anyhow::ensure!(
        ecash.address(false, 1)?.to_string() == "bc1qnjg0jd8228aq7egyzacy8cys3knf9xvrerkf9g"
    );
    anyhow::ensure!(
        ecash.address(true, 0)?.to_string() == "bc1q8c6fshw2dlwun7ekn9qwf37cu2rn755upcp6el"
    );
    let signet = account(Network::Signet);
    anyhow::ensure!(
        signet.xpub_with_origin()
            == "[73c5da0a/84'/1'/0']tpubDC8msFGeGuwnKG9Upg7DM2b4DaRqg3CUZa5g8v2SRQ6K4NSkxUgd7HsL2XVWbVm39yBA4LAxysQAm397zwQSQoQgewGiYZqrA9DsP4zbQ1M"
    );
    anyhow::ensure!(
        signet.address(false, 3)?.to_string() == "tb1qynpgs6wap6h9uvy7j0xlesew2w82qn038zm5km"
    );
    Ok(())
}

#[test]
fn l1_addresses_hold_scripts() -> anyhow::Result<()> {
    let ecash = account(Network::ECash);
    let addresses = l1::addresses(&ecash, false, 1, 2)?;
    anyhow::ensure!(addresses.len() == 2);
    anyhow::ensure!(addresses[0].index == 1);
    anyhow::ensure!(addresses[0].address == "bc1qnjg0jd8228aq7egyzacy8cys3knf9xvrerkf9g");
    anyhow::ensure!(
        addresses[0].script_pubkey == ecash.address(false, 1)?.script_pubkey().into_bytes()
    );
    anyhow::ensure!(matches!(
        l1::addresses(&ecash, false, u32::MAX, 2),
        Err(Error::AddressRange)
    ));
    Ok(())
}

#[test]
fn output_script_names_address_and_type() -> anyhow::Result<()> {
    let signet = account(Network::Signet);
    let address = signet.address(false, 3)?;
    let paid = l1::output_script(Network::Signet, address.script_pubkey().as_bytes());
    anyhow::ensure!(paid.address.as_deref() == Some("tb1qynpgs6wap6h9uvy7j0xlesew2w82qn038zm5km"));
    anyhow::ensure!(paid.script_type == "witness_v0_keyhash");
    let data = l1::output_script(Network::Signet, &[0x6a, 0x02, 0x68, 0x69]);
    anyhow::ensure!(data.address.is_none());
    anyhow::ensure!(data.script_type == "nulldata");
    Ok(())
}

#[test]
fn wallet_view_round_trip() -> anyhow::Result<()> {
    let view = view(Network::Signet);
    let decoded = WalletView::decode(view.encode_to_vec().as_slice())?;
    anyhow::ensure!(decoded == view);
    anyhow::ensure!(decoded.kind == i32::from(WalletKind::Keys));
    anyhow::ensure!(decoded.network == "signet");
    for (bytes, expected) in decoded.thunder_addresses.iter().zip(NODE_WALLET_ADDRESSES) {
        anyhow::ensure!(thunder::parse_address_bytes(bytes)?.as_base58() == expected);
    }
    anyhow::ensure!(decoded.thunder_addresses.len() == 3);
    Ok(())
}

#[test]
fn account_rejects_other_network_xpub() {
    let mut view = view(Network::Signet);
    view.network = "ecash".to_owned();
    assert!(matches!(
        Account::from_view(&view),
        Err(Error::AccountKeyNetwork)
    ));
    view.network = "mainnet".to_owned();
    assert!(matches!(Account::from_view(&view), Err(Error::Network(_))));
}

#[test]
fn mnemonics() -> anyhow::Result<()> {
    for words in [12, 24] {
        let mnemonic = keys::mnemonic_generate(words)?;
        anyhow::ensure!(mnemonic.split(' ').count() == words as usize);
        keys::mnemonic_validate(&mnemonic)?;
    }
    anyhow::ensure!(matches!(
        keys::mnemonic_generate(13),
        Err(Error::WordCount(13))
    ));
    keys::mnemonic_validate(MNEMONIC)?;
    anyhow::ensure!(keys::mnemonic_validate(BAD_CHECKSUM_MNEMONIC).is_err());
    Ok(())
}

#[test]
fn mnemonic_from_entropy() -> anyhow::Result<()> {
    anyhow::ensure!(
        keys::mnemonic_from_entropy(&[0u8; 16])?
            == "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"
    );
    anyhow::ensure!(keys::mnemonic_from_entropy(&[0xffu8; 32])?.ends_with("zoo zoo vote"));
    anyhow::ensure!(matches!(
        keys::mnemonic_from_entropy(&[0u8; 20]),
        Err(Error::EntropyLength(20))
    ));
    Ok(())
}

const SLOT_9_NOP5: Treasury = Treasury {
    opcode: TreasuryOpcode::Nop5,
    slot: 9,
};
const SLOT_9_NOP8: Treasury = Treasury {
    opcode: TreasuryOpcode::Nop8,
    slot: 9,
};

/// Vectors from `M8TreasuryScript`, `depositDestination` and `opReturnScript` in sidechain-orchestrator.
#[test]
fn deposit_matches_orchestrator() -> anyhow::Result<()> {
    anyhow::ensure!(SLOT_9_NOP5.script().to_hex_string() == "b4010951");
    anyhow::ensure!(SLOT_9_NOP8.script().to_hex_string() == "b7010951");
    let slot_255 = Treasury {
        opcode: TreasuryOpcode::Nop8,
        slot: 255,
    };
    anyhow::ensure!(slot_255.script().to_hex_string() == "b701ff51");
    let address = "2oc4iJyBmMLn9max1ceg3Qdjdm1g";
    let op_return = "6a1c326f6334694a79426d4d4c6e396d6178316365673351646a646d3167";
    for destination in [
        address.to_owned(),
        format!("s9_{address}"),
        format!("s9_{address}_322ddf"),
        format!("s9_{address}_322DDF"),
    ] {
        anyhow::ensure!(deposit::destination(9, &destination)? == address);
        let outputs = deposit::outputs(SLOT_9_NOP5, &destination, 1_000)?;
        anyhow::ensure!(outputs[0].script_pubkey.to_hex_string() == "b4010951");
        anyhow::ensure!(outputs[0].value.to_sat() == 1_000);
        anyhow::ensure!(outputs[1].script_pubkey.to_hex_string() == op_return);
        anyhow::ensure!(outputs[1].value.to_sat() == 0);
    }
    let thunder_address = thunder::parse_address(address)?;
    anyhow::ensure!(
        thunder::deposit_address(&thunder_address.0)? == format!("s9_{address}_322ddf")
    );

    for bad in [
        format!("s9_{address}_000000"),
        format!("s8_{address}"),
        "s9_".to_owned(),
        "a_b".to_owned(),
        "s9_a_b_c".to_owned(),
        "bad-char".to_owned(),
        String::new(),
        "a".repeat(MAX_DESTINATION_LEN + 1),
    ] {
        anyhow::ensure!(matches!(
            deposit::destination(9, &bad),
            Err(Error::DepositDestination { .. })
        ));
    }

    let long = "a".repeat(MAX_DESTINATION_LEN);
    let outputs = deposit::outputs(SLOT_9_NOP8, &long, 1_000)?;
    anyhow::ensure!(
        outputs[1].script_pubkey.to_hex_string()
            == format!("6a4c50{}", "61".repeat(MAX_DESTINATION_LEN))
    );
    anyhow::ensure!(matches!(
        deposit::outputs(SLOT_9_NOP8, address, 0),
        Err(Error::DepositAmount)
    ));
    Ok(())
}

/// A CTIP transaction with `script` at output 1.
fn ctip(script: &[u8]) -> Ctip {
    let tx = Transaction {
        version: Version::TWO,
        lock_time: LockTime::ZERO,
        input: vec![TxIn {
            previous_output: OutPoint::new(bitcoin::Txid::from_byte_array([3; 32]), 0),
            script_sig: ScriptBuf::new(),
            sequence: Sequence::MAX,
            witness: Witness::new(),
        }],
        output: vec![
            TxOut {
                value: Amount::from_sat(1_000),
                script_pubkey: ScriptBuf::new_op_return([1, 2]),
            },
            TxOut {
                value: Amount::from_sat(500_000),
                script_pubkey: ScriptBuf::from_bytes(script.to_vec()),
            },
        ],
    };
    Ctip {
        txid: tx.compute_txid().to_byte_array().to_vec(),
        vout: 1,
        raw: serialize(&tx),
    }
}

#[test]
fn treasury_from_ctip() -> anyhow::Result<()> {
    for (script, want) in [
        ([0xb4, 0x01, 9, 0x51], SLOT_9_NOP5),
        ([0xb7, 0x01, 9, 0x51], SLOT_9_NOP8),
    ] {
        let treasury = Treasury::from_ctip(9, &ctip(&script))?;
        anyhow::ensure!(treasury == want);
        anyhow::ensure!(treasury.script().as_bytes() == script);
    }

    for script in [
        &[0xb5, 0x01, 9, 0x51][..],
        &[0x61, 0x01, 9, 0x51],
        &[0xb4, 0x02, 9, 0x51],
        &[0xb4, 0x01, 9, 0x52],
        &[0xb4, 0x01, 9],
        &[0xb4, 0x01, 9, 0x51, 0x51],
        &[],
        &hex_bytes("0014751e76e8199196d454941c45d1b3a323f1433bd6"),
    ] {
        anyhow::ensure!(Treasury::parse(script).is_none());
        anyhow::ensure!(matches!(
            Treasury::from_ctip(9, &ctip(script)),
            Err(Error::CtipScript)
        ));
    }

    let nop5 = ctip(&[0xb4, 0x01, 9, 0x51]);
    anyhow::ensure!(matches!(
        Treasury::from_ctip(8, &nop5),
        Err(Error::CtipSlot { want: 8, got: 9 })
    ));
    let other_vout = Ctip {
        vout: 0,
        ..ctip(&[0xb4, 0x01, 9, 0x51])
    };
    anyhow::ensure!(matches!(
        Treasury::from_ctip(9, &other_vout),
        Err(Error::CtipScript)
    ));
    let no_vout = Ctip {
        vout: 2,
        ..ctip(&[0xb4, 0x01, 9, 0x51])
    };
    anyhow::ensure!(matches!(
        Treasury::from_ctip(9, &no_vout),
        Err(Error::CtipVout {
            vout: 2,
            outputs: 2
        })
    ));
    let other_txid = Ctip {
        txid: vec![0; 32],
        ..ctip(&[0xb4, 0x01, 9, 0x51])
    };
    anyhow::ensure!(matches!(
        Treasury::from_ctip(9, &other_txid),
        Err(Error::CtipTxid)
    ));
    let bad_raw = Ctip {
        raw: vec![1, 2, 3],
        ..ctip(&[0xb4, 0x01, 9, 0x51])
    };
    anyhow::ensure!(matches!(
        Treasury::from_ctip(9, &bad_raw),
        Err(Error::RawTx(_))
    ));
    Ok(())
}

fn hex_bytes(hex: &str) -> Vec<u8> {
    (0..hex.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&hex[i..i + 2], 16).unwrap())
        .collect()
}

/// A transaction that pays `values` to receive addresses 0, 1, ...
fn funding_tx(account: &Account, values: &[u64]) -> Transaction {
    Transaction {
        version: Version::TWO,
        lock_time: LockTime::ZERO,
        input: vec![TxIn {
            previous_output: OutPoint::new(bitcoin::Txid::from_byte_array([7; 32]), 0),
            script_sig: ScriptBuf::new(),
            sequence: Sequence::MAX,
            witness: Witness::new(),
        }],
        output: values
            .iter()
            .zip(0..)
            .map(|(&value, index)| TxOut {
                value: Amount::from_sat(value),
                script_pubkey: account.address(false, index).unwrap().script_pubkey(),
            })
            .collect(),
    }
}

fn utxos(funding: &Transaction) -> Vec<l1::Utxo> {
    funding
        .output
        .iter()
        .zip(0..)
        .map(|(out, index)| l1::Utxo {
            txid: funding.compute_txid().to_byte_array().to_vec(),
            vout: index,
            value_sats: out.value.to_sat(),
            change: false,
            index,
            site: None,
        })
        .collect()
}

fn verify_consensus(raw: &[u8], prev: &Transaction) -> anyhow::Result<Transaction> {
    let tx: Transaction = deserialize(raw)?;
    for (index, input) in tx.input.iter().enumerate() {
        anyhow::ensure!(input.previous_output.txid == prev.compute_txid());
        let spent = &prev.output[input.previous_output.vout as usize];
        bitcoinconsensus::verify(
            spent.script_pubkey.as_bytes(),
            spent.value.to_sat(),
            raw,
            None,
            index,
        )
        .map_err(|err| anyhow::anyhow!("input {index}: {err:?}"))?;
    }
    Ok(tx)
}

#[test]
fn l1_send_signs_and_verifies() -> anyhow::Result<()> {
    let account = account(Network::Signet);
    let funding = funding_tx(&account, &[30_000, 50_000]);
    let recipient = "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx";
    let built = deposit::build_send(
        &account,
        &utxos(&funding),
        &[],
        &[l1::Recipient {
            address: recipient.to_owned(),
            value_sats: 60_000,
        }],
        2.0,
        5,
        None,
    )?;
    let preview = &built.preview;
    anyhow::ensure!(preview.inputs.len() == 2);
    anyhow::ensure!(preview.outputs.len() == 2);
    anyhow::ensure!(preview.outputs[0].address.as_deref() == Some(recipient));
    anyhow::ensure!(!preview.outputs[0].change);
    anyhow::ensure!(preview.outputs[1].change);
    anyhow::ensure!(preview.outputs[1].address == Some(account.address(true, 5)?.to_string()));
    let total_out: u64 = preview.outputs.iter().map(|out| out.value_sats).sum();
    anyhow::ensure!(total_out + preview.fee_sats == 80_000);
    anyhow::ensure!(preview.fee_sats >= 2 * preview.vsize);

    let raw = l1::sign(&built.psbt, &seed(), &[serialize(&funding)])?;
    let tx = verify_consensus(&raw, &funding)?;
    anyhow::ensure!(tx.vsize() as u64 <= preview.vsize);
    anyhow::ensure!(
        tx.input
            .iter()
            .all(|input| input.sequence == Sequence::ENABLE_RBF_NO_LOCKTIME)
    );
    Ok(())
}

#[test]
fn l1_send_rejects_other_network_and_low_funds() -> anyhow::Result<()> {
    let account = account(Network::Signet);
    let funding = funding_tx(&account, &[10_000]);
    let send = |address: &str, value_sats| {
        deposit::build_send(
            &account,
            &utxos(&funding),
            &[],
            &[l1::Recipient {
                address: address.to_owned(),
                value_sats,
            }],
            1.0,
            0,
            None,
        )
    };
    anyhow::ensure!(matches!(
        send("bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4", 1_000),
        Err(Error::AddressNetwork(_))
    ));
    anyhow::ensure!(matches!(
        send("tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx", 10_000),
        Err(Error::InsufficientFunds { .. })
    ));
    anyhow::ensure!(matches!(
        send("tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx", 293),
        Err(Error::Dust {
            value_sats: 293,
            dust_sats: 294
        })
    ));
    Ok(())
}

#[test]
fn l1_send_adds_op_return_before_change() -> anyhow::Result<()> {
    let account = account(Network::Signet);
    let funding = funding_tx(&account, &[30_000, 50_000]);
    let recipient = "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx";
    let data = [0xab; 56];
    let built = deposit::build_send(
        &account,
        &utxos(&funding),
        &[],
        &[l1::Recipient {
            address: recipient.to_owned(),
            value_sats: 60_000,
        }],
        2.0,
        5,
        Some(&data),
    )?;
    let outputs = &built.preview.outputs;
    anyhow::ensure!(outputs.len() == 3);
    anyhow::ensure!(outputs[0].address.as_deref() == Some(recipient));
    let op_return = &outputs[1];
    anyhow::ensure!(op_return.address.is_none());
    anyhow::ensure!(op_return.value_sats == 0);
    anyhow::ensure!(!op_return.change);
    let script = ScriptBuf::from_bytes(op_return.script_pubkey.clone());
    anyhow::ensure!(script.is_op_return());
    anyhow::ensure!(script.as_bytes()[2..] == data);
    anyhow::ensure!(outputs[2].change);

    let raw = l1::sign(&built.psbt, &seed(), &[serialize(&funding)])?;
    let tx = verify_consensus(&raw, &funding)?;
    anyhow::ensure!(tx.output[1].script_pubkey == script);
    anyhow::ensure!(tx.vsize() as u64 <= built.preview.vsize);
    anyhow::ensure!(built.preview.fee_sats >= 2 * built.preview.vsize);
    Ok(())
}

#[test]
fn l1_send_rejects_bad_op_return() -> anyhow::Result<()> {
    let account = account(Network::Signet);
    let funding = funding_tx(&account, &[30_000]);
    let recipients = [l1::Recipient {
        address: "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx".to_owned(),
        value_sats: 10_000,
    }];
    anyhow::ensure!(matches!(
        deposit::build_send(
            &account,
            &utxos(&funding),
            &[],
            &recipients,
            1.0,
            0,
            Some(&[0; 100_001])
        ),
        Err(Error::OpReturnLength {
            len: 100_001,
            max: 100_000
        })
    ));
    anyhow::ensure!(matches!(
        deposit::build_send(&account, &utxos(&funding), &[], &[], 1.0, 0, Some(&[0; 56])),
        Err(Error::NoRecipients)
    ));
    Ok(())
}

#[test]
fn l1_data_send_pays_the_exact_fee() -> anyhow::Result<()> {
    let account = account(Network::Signet);
    let funding = funding_tx(&account, &[30_000, 50_000]);
    let data = [0xcd; 313];
    let built = l1::build_data(&account, &utxos(&funding), &data, l1::Fee::Sats(4_321), 5)?;
    let outputs = &built.preview.outputs;
    anyhow::ensure!(outputs.len() == 2);
    let script = ScriptBuf::from_bytes(outputs[0].script_pubkey.clone());
    anyhow::ensure!(script.is_op_return());
    anyhow::ensure!(outputs[0].value_sats == 0);
    anyhow::ensure!(outputs[1].change);
    anyhow::ensure!(built.preview.fee_sats == 4_321);

    let raw = l1::sign(&built.psbt, &seed(), &[serialize(&funding)])?;
    let tx = verify_consensus(&raw, &funding)?;
    anyhow::ensure!(tx.output[0].script_pubkey.as_bytes().ends_with(&data));
    anyhow::ensure!(tx.vsize() as u64 <= built.preview.vsize);
    Ok(())
}

#[test]
fn l1_data_send_pays_the_exact_fee_from_whole_coins() -> anyhow::Result<()> {
    let account = account(Network::ECash);
    for values in [vec![100_000_000], vec![100_000_000; 5]] {
        let funding = funding_tx(&account, &values);
        let built = l1::build_data(
            &account,
            &utxos(&funding),
            &[0xab; 20],
            l1::Fee::Sats(6_886),
            0,
        )?;
        anyhow::ensure!(built.preview.fee_sats == 6_886);
        anyhow::ensure!(built.preview.inputs.len() == 1);
        anyhow::ensure!(built.preview.outputs[1].value_sats == 100_000_000 - 6_886);
    }
    Ok(())
}

#[test]
fn l1_data_send_at_a_fee_rate() -> anyhow::Result<()> {
    let account = account(Network::Signet);
    let funding = funding_tx(&account, &[30_000]);
    let built = l1::build_data(
        &account,
        &utxos(&funding),
        b"CN",
        l1::Fee::RateSatVb(3.0),
        0,
    )?;
    anyhow::ensure!(built.preview.fee_sats >= 3 * built.preview.vsize);
    Ok(())
}

#[test]
fn l1_data_send_rejects_a_fee_below_relay() -> anyhow::Result<()> {
    let account = account(Network::Signet);
    let funding = funding_tx(&account, &[30_000]);
    anyhow::ensure!(matches!(
        l1::build_data(&account, &utxos(&funding), b"CN", l1::Fee::Sats(10), 0),
        Err(Error::FeeBelowRelay { fee_sats: 10, .. })
    ));
    Ok(())
}

#[test]
fn coin_news_comment_hash_matches_the_node() -> anyhow::Result<()> {
    let parent: [u8; 12] = std::array::from_fn(|i| i as u8 + 1);
    let tlvs = <Vec<u8> as bitcoin::hex::FromHex>::from_hex("02094e69636520706f7374")?;
    anyhow::ensure!(
        bitcoin::hex::DisplayHex::to_lower_hex_string(
            &coinnews::comment_sig_hash(&parent, &tlvs)[..]
        ) == "ebf0089c5e9b6f2d64ca097721b757c9a22bc26260067f6b133094966148469b"
    );
    Ok(())
}

#[test]
fn coin_news_comment_signature_verifies() -> anyhow::Result<()> {
    let parent: [u8; 12] = std::array::from_fn(|i| i as u8 + 1);
    let tlvs = <Vec<u8> as bitcoin::hex::FromHex>::from_hex("02094e69636520706f7374")?;
    let signed = coinnews::sign_comment(&seed(), &parent, &tlvs)?;
    let again = coinnews::sign_comment(&seed(), &parent, b"")?;
    anyhow::ensure!(signed.author == again.author);
    let secp = bitcoin::secp256k1::Secp256k1::verification_only();
    secp.verify_schnorr(
        &bitcoin::secp256k1::schnorr::Signature::from_slice(&signed.sig)?,
        &bitcoin::secp256k1::Message::from_digest(coinnews::comment_sig_hash(&parent, &tlvs)),
        &bitcoin::secp256k1::XOnlyPublicKey::from_slice(&signed.author)?,
    )?;
    anyhow::ensure!(matches!(
        coinnews::sign_comment(&seed(), &parent[..11], &tlvs),
        Err(Error::HashLength {
            field: "parent",
            len: 11
        })
    ));
    Ok(())
}

#[test]
fn sign_l1_checks_prev_txs() -> anyhow::Result<()> {
    let account = account(Network::Signet);
    let funding = funding_tx(&account, &[30_000]);
    let mut lying = utxos(&funding);
    lying[0].value_sats = 3_000_000;
    let recipient = l1::Recipient {
        address: "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx".to_owned(),
        value_sats: 10_000,
    };
    let built = deposit::build_send(
        &account,
        &lying,
        &[],
        std::slice::from_ref(&recipient),
        1.0,
        0,
        None,
    )?;
    anyhow::ensure!(matches!(
        l1::sign(&built.psbt, &seed(), &[serialize(&funding)]),
        Err(Error::PrevoutMismatch { input: 0 })
    ));

    let built = deposit::build_send(&account, &utxos(&funding), &[], &[recipient], 1.0, 0, None)?;
    anyhow::ensure!(matches!(
        l1::sign(&built.psbt, &seed(), &[]),
        Err(Error::MissingPrevTx { input: 0 })
    ));
    let other_seed = keys::seed_from_mnemonic(MNEMONIC, "passphrase")?;
    anyhow::ensure!(matches!(
        l1::sign(&built.psbt, &other_seed, &[serialize(&funding)]),
        Err(Error::InputKeyMismatch { input: 0 })
    ));
    Ok(())
}

#[test]
fn deposit_signs_with_orchestrator_layout() -> anyhow::Result<()> {
    let account = account(Network::Regtest);
    let funding = funding_tx(&account, &[100_000]);
    for script in [[0xb4, 0x01, 9, 0x51], [0xb7, 0x01, 9, 0x51]] {
        let built = deposit::build_send(
            &account,
            &utxos(&funding),
            &[deposit::Deposit {
                treasury: Treasury::from_ctip(9, &ctip(&script))?,
                destination: "s9_2oc4iJyBmMLn9max1ceg3Qdjdm1g_322ddf",
                amount_sats: 40_000,
            }],
            &[],
            1.0,
            2,
            None,
        )?;
        let raw = l1::sign(&built.psbt, &seed(), &[serialize(&funding)])?;
        let tx = verify_consensus(&raw, &funding)?;
        anyhow::ensure!(tx.output.len() == 3);
        anyhow::ensure!(tx.output[0].script_pubkey.as_bytes() == script);
        anyhow::ensure!(tx.output[0].value.to_sat() == 40_000);
        anyhow::ensure!(
            tx.output[1].script_pubkey.to_hex_string()
                == "6a1c326f6334694a79426d4d4c6e396d6178316365673351646a646d3167"
        );
        anyhow::ensure!(tx.output[2].script_pubkey == account.address(true, 2)?.script_pubkey());
        anyhow::ensure!(built.preview.outputs[1].address.is_none());
        anyhow::ensure!(
            deposit::parse(&raw)?
                == Some(deposit::Parsed {
                    slot: 9,
                    destination: "2oc4iJyBmMLn9max1ceg3Qdjdm1g".to_owned(),
                    amount_sats: 40_000,
                })
        );
    }
    anyhow::ensure!(deposit::parse(&serialize(&funding))?.is_none());
    Ok(())
}

#[test]
fn deposit_and_payment_share_one_transaction() -> anyhow::Result<()> {
    let account = account(Network::Regtest);
    let funding = funding_tx(&account, &[100_000]);
    let recipient = "bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080";
    let slot_10 = Treasury {
        opcode: SLOT_9_NOP5.opcode,
        slot: 10,
    };
    let built = deposit::build_send(
        &account,
        &utxos(&funding),
        &[
            deposit::Deposit {
                treasury: SLOT_9_NOP5,
                destination: "s9_2oc4iJyBmMLn9max1ceg3Qdjdm1g_322ddf",
                amount_sats: 40_000,
            },
            deposit::Deposit {
                treasury: slot_10,
                destination: "otheraddress",
                amount_sats: 7_000,
            },
        ],
        &[l1::Recipient {
            address: recipient.to_owned(),
            value_sats: 20_000,
        }],
        2.0,
        3,
        None,
    )?;
    let raw = l1::sign(&built.psbt, &seed(), &[serialize(&funding)])?;
    let tx = verify_consensus(&raw, &funding)?;
    anyhow::ensure!(tx.input.len() == 1, "a deposit request spends no CTIP");
    anyhow::ensure!(tx.output.len() == 6);
    anyhow::ensure!(tx.output[0].script_pubkey == SLOT_9_NOP5.script());
    anyhow::ensure!(tx.output[0].value.to_sat() == 40_000);
    anyhow::ensure!(
        tx.output[1].script_pubkey.to_hex_string()
            == "6a1c326f6334694a79426d4d4c6e396d6178316365673351646a646d3167"
    );
    anyhow::ensure!(tx.output[2].script_pubkey == slot_10.script());
    anyhow::ensure!(tx.output[2].value.to_sat() == 7_000);
    anyhow::ensure!(tx.output[3].script_pubkey.to_hex_string() == "6a0c6f7468657261646472657373");
    anyhow::ensure!(tx.output[4].value.to_sat() == 20_000);
    anyhow::ensure!(tx.output[5].script_pubkey == account.address(true, 3)?.script_pubkey());
    anyhow::ensure!(built.preview.outputs[5].change);
    let outputs_sats: u64 = tx.output.iter().map(|o| o.value.to_sat()).sum();
    anyhow::ensure!(built.preview.fee_sats == 100_000 - outputs_sats);
    anyhow::ensure!(built.preview.fee_sats == (2 * built.preview.vsize));
    anyhow::ensure!(tx.vsize() as u64 <= built.preview.vsize);
    anyhow::ensure!(
        deposit::parse(&raw)?
            == Some(deposit::Parsed {
                slot: 9,
                destination: "2oc4iJyBmMLn9max1ceg3Qdjdm1g".to_owned(),
                amount_sats: 40_000,
            })
    );

    let twice = deposit::build_send(
        &account,
        &utxos(&funding),
        &[
            deposit::Deposit {
                treasury: SLOT_9_NOP5,
                destination: "one",
                amount_sats: 1_000,
            },
            deposit::Deposit {
                treasury: SLOT_9_NOP5,
                destination: "two",
                amount_sats: 1_000,
            },
        ],
        &[],
        1.0,
        0,
        None,
    );
    anyhow::ensure!(matches!(twice, Err(Error::DepositSlotTwice { slot: 9 })));
    Ok(())
}

/// `replay.ApplyLockTime` in sidechain-orchestrator.
fn go_apply_lock_time(tx: &mut Transaction, lock_time: u32) {
    tx.lock_time = LockTime::from_consensus(lock_time);
    for input in &mut tx.input {
        if input.sequence == Sequence::MAX {
            input.sequence = Sequence(Sequence::MAX.0 - 1);
        }
    }
}

/// Unsigned tx of `built`, and the same tx stamped as the node wallet does on `network`.
fn node_wallet_tx(
    network: Network,
    built: &l1::Built,
) -> anyhow::Result<(Transaction, Transaction)> {
    let tx = bitcoin::Psbt::deserialize(&built.psbt)?.unsigned_tx;
    let mut want = tx.clone();
    want.lock_time = LockTime::ZERO;
    if network == Network::ECash {
        go_apply_lock_time(&mut want, 499_999_998);
    }
    Ok((tx, want))
}

#[test]
fn l1_lock_time_matches_node_wallet() -> anyhow::Result<()> {
    let cases = [
        (
            Network::ECash,
            "bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4",
            499_999_998,
        ),
        (
            Network::Signet,
            "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx",
            0,
        ),
        (
            Network::Regtest,
            "bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080",
            0,
        ),
    ];
    for (network, recipient, lock_time) in cases {
        let account = account(network);
        let funding = funding_tx(&account, &[30_000, 50_000]);
        let send = deposit::build_send(
            &account,
            &utxos(&funding),
            &[],
            &[l1::Recipient {
                address: recipient.to_owned(),
                value_sats: 60_000,
            }],
            2.0,
            5,
            None,
        )?;
        let deposit = deposit::build_send(
            &account,
            &utxos(&funding),
            &[deposit::Deposit {
                treasury: SLOT_9_NOP5,
                destination: "2oc4iJyBmMLn9max1ceg3Qdjdm1g",
                amount_sats: 40_000,
            }],
            &[],
            1.0,
            2,
            None,
        )?;
        for built in [send, deposit] {
            let (tx, want) = node_wallet_tx(network, &built)?;
            anyhow::ensure!(tx == want, "{network:?}: {tx:?} != {want:?}");
            anyhow::ensure!(tx.lock_time.to_consensus_u32() == lock_time);
            anyhow::ensure!(tx.input.iter().all(|input| input.sequence != Sequence::MAX));
            let raw = l1::sign(&built.psbt, &seed(), &[serialize(&funding)])?;
            let signed = verify_consensus(&raw, &funding)?;
            anyhow::ensure!(signed.lock_time.to_consensus_u32() == lock_time);
        }
    }
    Ok(())
}

/// Vectors from `signmessage.Sign` in bitwindowd.
#[test]
fn sign_message_matches_bitwindowd() -> anyhow::Result<()> {
    let signature = message::sign(
        &account(Network::ECash),
        &seed(),
        false,
        3,
        "hello bitwindow",
    )?;
    anyhow::ensure!(
        signature
            == "J8ceqPmqvAj9Ujgm6FiLjQIx08zjvZus7v+lnTzFCJKcfoldqZUMCBN/SVvpbtV5FIXpMRvLGKc1OTj8MqW5oy8="
    );
    let signature = message::sign(
        &account(Network::Signet),
        &seed(),
        false,
        3,
        "hello bitwindow",
    )?;
    anyhow::ensure!(
        signature
            == "KE5Q5e8oPkmjOla5puajXtqr0uuS306Vo6UnxaXXvVtVXl1aO8pB0D0J0OHvLhNCjKHHsqwTJJdnLnfQ5fI9ZHY="
    );
    let other_seed = keys::seed_from_mnemonic(MNEMONIC, "passphrase")?;
    anyhow::ensure!(matches!(
        message::sign(&account(Network::Signet), &other_seed, false, 3, "x"),
        Err(Error::SeedMismatch)
    ));
    Ok(())
}

fn thunder_utxo(address_index: u32, vout: u32, value_sats: u64) -> thunder::Utxo {
    thunder::Utxo {
        outpoint: thunder::ThunderOutPoint::Regular(thunder::OutPointRef {
            txid: vec![1; 32],
            vout,
        }),
        address: thunder::address(&seed(), address_index).unwrap().0.to_vec(),
        value_sats,
        address_index,
        site_origin: None,
        site_slot: None,
        withdrawal: None,
    }
}

fn verify_thunder(tx: &thunder_types::AuthorizedTransaction) -> anyhow::Result<()> {
    let json = serde_json::to_vec(tx)?;
    let parsed: thunder_types::AuthorizedTransaction = serde_json::from_slice(&json)?;
    let ctxt = BatchVerificationContext::new(&mut rand::rng());
    verify_authorized_transaction(&ctxt, &parsed)?;
    Ok(())
}

#[test]
fn thunder_addresses_match_node_wallet() -> anyhow::Result<()> {
    for (position, expected) in (0..).zip(NODE_WALLET_ADDRESSES) {
        anyhow::ensure!(thunder::address(&seed(), position)?.as_base58() == expected);
    }
    Ok(())
}

#[test]
fn thunder_transfer_signs_with_change() -> anyhow::Result<()> {
    let seed = seed();
    let change = thunder::address(&seed, 2)?;
    let dest = [9u8; 20];
    let mut deposit_utxo = thunder_utxo(1, 0, 5_000);
    deposit_utxo.outpoint = thunder::ThunderOutPoint::Deposit(thunder::OutPointRef {
        txid: vec![2; 32],
        vout: 3,
    });
    let tx = thunder::transfer(
        &seed,
        &[thunder_utxo(0, 0, 6_000), deposit_utxo],
        &[thunder::Recipient {
            address: dest.to_vec(),
            value_sats: 10_000,
        }],
        300,
        &change.0,
    )?;
    verify_thunder(&tx)?;
    let outputs = &tx.transaction.outputs.0;
    anyhow::ensure!(outputs.len() == 2);
    anyhow::ensure!(outputs[0].address.0 == dest);
    anyhow::ensure!(outputs[0].get_value().to_sat() == 10_000);
    anyhow::ensure!(outputs[1].address == change);
    anyhow::ensure!(outputs[1].get_value().to_sat() == 700);
    anyhow::ensure!(matches!(
        tx.transaction.inputs.0[1].0,
        thunder_types::transaction::OutPoint::Deposit(_)
    ));
    Ok(())
}

#[test]
fn thunder_transfer_rejects_bad_inputs() -> anyhow::Result<()> {
    let seed = seed();
    let own = thunder::address(&seed, 0)?.0;
    let recipient = thunder::Recipient {
        address: own.to_vec(),
        value_sats: 1_000,
    };
    let mut wrong_index = thunder_utxo(0, 0, 6_000);
    wrong_index.address_index = 1;
    anyhow::ensure!(matches!(
        thunder::transfer(
            &seed,
            &[wrong_index],
            std::slice::from_ref(&recipient),
            1,
            &own
        ),
        Err(Error::ThunderAddressMismatch { input: 0 })
    ));
    anyhow::ensure!(matches!(
        thunder::transfer(&seed, &[thunder_utxo(0, 0, 1_000)], &[recipient], 1, &own),
        Err(Error::InsufficientFunds {
            available_sats: 1_000,
            needed_sats: 1_001
        })
    ));
    Ok(())
}

#[test]
fn thunder_withdrawal_signs() -> anyhow::Result<()> {
    let seed = seed();
    let change = thunder::address(&seed, 1)?;
    let mainchain_address = "bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080";
    let withdrawal = thunder::Withdrawal {
        mainchain_address: mainchain_address.to_owned(),
        amount_sats: 5_000,
        fee_sats: 100,
        mainchain_fee_sats: 1_000,
        change_address: change.0.to_vec(),
    };
    let tx = thunder::withdrawal(
        &seed,
        Network::Regtest,
        &[thunder_utxo(0, 0, 10_000)],
        &withdrawal,
    )?;
    verify_thunder(&tx)?;
    let outputs = &tx.transaction.outputs.0;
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
    anyhow::ensure!(matches!(
        thunder::withdrawal(
            &seed,
            Network::Signet,
            &[thunder_utxo(0, 0, 10_000)],
            &withdrawal
        ),
        Err(Error::AddressNetwork(_))
    ));
    Ok(())
}

#[test]
fn thunder_parse_address_accepts_both_forms() -> anyhow::Result<()> {
    let address = thunder::address(&seed(), 0)?;
    let deposit = address.format_for_deposit();
    anyhow::ensure!(thunder::parse_address(&deposit)? == address);
    anyhow::ensure!(thunder::parse_address(&address.as_base58())? == address);
    let mut bad_checksum = deposit.clone();
    let last = bad_checksum.pop().unwrap();
    bad_checksum.push(if last == '0' { '1' } else { '0' });
    anyhow::ensure!(matches!(
        thunder::parse_address(&bad_checksum),
        Err(Error::ThunderDepositAddress)
    ));
    Ok(())
}

#[test]
fn wallet_seed_decodes() -> anyhow::Result<()> {
    let from_proto = keys::seed_from_wallet_seed(&wallet_seed(MNEMONIC))?;
    anyhow::ensure!(*from_proto == *seed());
    Ok(())
}

#[test]
fn passphrase_is_normalized() -> anyhow::Result<()> {
    let composed = keys::seed_from_mnemonic(MNEMONIC, "caf\u{e9}")?;
    let decomposed = keys::seed_from_mnemonic(MNEMONIC, "cafe\u{301}")?;
    anyhow::ensure!(*composed == *decomposed);
    Ok(())
}

/// Truthcoin node wallet addresses of the test mnemonic: `voter_address`, then `get_new_address` three times
const TRUTHCOIN_NODE_WALLET_ADDRESSES: [&str; 4] = [
    "3YnVG4jVEYvX5NSextxCqV9VE11n",
    "TMCi4dtasbUgeyxcbAFQ682rUxp",
    "2EnN7E3fBRonWqdqo4yZvi5sucsT",
    "3KoeqvuApMQJjWsn7ihSc8X39Eow",
];

fn truthcoin_utxo(key_index: u32, vout: u32, value_sats: u64) -> truthcoin::Utxo {
    truthcoin::Utxo {
        outpoint: truthcoin::TruthcoinOutPoint::Regular(truthcoin::OutPointRef {
            txid: vec![1; 32],
            vout,
        }),
        address: truthcoin::address(&seed(), key_index).unwrap().0.to_vec(),
        value_sats,
        key_index,
        site_origin: None,
        site_slot: None,
        withdrawal: None,
        held: false,
    }
}

/// Check `tx` as the node reads it: JSON from `submit_transaction`, bincode on the wire, and the
/// node's signature checks.
fn verify_truthcoin(tx: &truthcoin_dc_types::AuthorizedTransaction) -> anyhow::Result<()> {
    use truthcoin_dc_types::authorization::{
        BatchVerificationContext, verify_actor_proof, verify_authorized_transaction,
    };

    let parsed: truthcoin_dc_types::AuthorizedTransaction =
        serde_json::from_slice(&serde_json::to_vec(tx)?)?;
    anyhow::ensure!(parsed.transaction.txid() == tx.transaction.txid());
    let wire = bincode::serialize(&parsed)?;
    let from_wire: truthcoin_dc_types::AuthorizedTransaction = bincode::deserialize(&wire)?;
    anyhow::ensure!(bincode::serialize(&from_wire)? == wire);
    anyhow::ensure!(from_wire.transaction.txid() == tx.transaction.txid());
    let ctxt = BatchVerificationContext::new(&mut rand::rng());
    verify_authorized_transaction(&ctxt, &from_wire)?;
    verify_actor_proof(&from_wire)?;
    Ok(())
}

fn truthcoin_fee(tx: &truthcoin_dc_types::AuthorizedTransaction, spent_sats: u64) -> u64 {
    let out: u64 = tx
        .transaction
        .outputs
        .0
        .iter()
        .map(|output| truthcoin_dc_types::GetValue::get_value(output).to_sat())
        .sum();
    spent_sats - out
}

#[test]
fn truthcoin_addresses_match_node_wallet() -> anyhow::Result<()> {
    for (key_index, expected) in (0..).zip(TRUTHCOIN_NODE_WALLET_ADDRESSES) {
        anyhow::ensure!(truthcoin::address(&seed(), key_index)?.as_base58() == expected);
    }
    Ok(())
}

#[test]
fn truthcoin_transfer_pays_the_node_minimum_fee() -> anyhow::Result<()> {
    let seed = seed();
    let change = truthcoin::address(&seed, 3)?;
    let dest = [9u8; 20];
    let mut deposit_utxo = truthcoin_utxo(2, 0, 5_000);
    deposit_utxo.outpoint = truthcoin::TruthcoinOutPoint::Deposit(truthcoin::OutPointRef {
        txid: vec![2; 32],
        vout: 3,
    });
    let tx = truthcoin::transfer(
        &seed,
        &[truthcoin_utxo(1, 0, 6_000), deposit_utxo],
        &[truthcoin::Recipient {
            address: dest.to_vec(),
            value_sats: 10_000,
        }],
        1,
        &change.0,
    )?;
    verify_truthcoin(&tx)?;
    let outputs = &tx.transaction.outputs.0;
    anyhow::ensure!(outputs.len() == 2);
    anyhow::ensure!(outputs[0].address.0 == dest);
    anyhow::ensure!(outputs[1].address == change);
    let min_fee = truthcoin_dc_types::fee::min_tx_fee(&tx.transaction, false)?.to_sat();
    anyhow::ensure!(truthcoin_fee(&tx, 11_000) == min_fee);
    anyhow::ensure!(tx.actor_proof.is_none());
    Ok(())
}

#[test]
fn truthcoin_transfer_spends_only_what_it_needs() -> anyhow::Result<()> {
    let seed = seed();
    let own = truthcoin::address(&seed, 1)?.0;
    let recipient = truthcoin::Recipient {
        address: own.to_vec(),
        value_sats: 1_000,
    };
    let tx = truthcoin::transfer(
        &seed,
        &[truthcoin_utxo(1, 0, 5_000), truthcoin_utxo(1, 1, 5_000)],
        std::slice::from_ref(&recipient),
        1,
        &own,
    )?;
    anyhow::ensure!(tx.transaction.inputs.len() == 1);
    let mut wrong_index = truthcoin_utxo(1, 0, 6_000);
    wrong_index.key_index = 2;
    anyhow::ensure!(matches!(
        truthcoin::transfer(
            &seed,
            &[wrong_index],
            std::slice::from_ref(&recipient),
            1,
            &own
        ),
        Err(Error::TruthcoinAddressMismatch { input: 0 })
    ));
    anyhow::ensure!(matches!(
        truthcoin::transfer(&seed, &[truthcoin_utxo(1, 0, 1_000)], &[recipient], 1, &own),
        Err(Error::InsufficientFunds {
            available_sats: 1_000,
            ..
        })
    ));
    Ok(())
}

#[test]
fn truthcoin_withdrawal_signs() -> anyhow::Result<()> {
    let seed = seed();
    let change = truthcoin::address(&seed, 1)?;
    let withdrawal = truthcoin::Withdrawal {
        mainchain_address: "bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080".to_owned(),
        amount_sats: 5_000,
        mainchain_fee_sats: 1_000,
        fee_rate: 1,
        change_address: change.0.to_vec(),
    };
    let tx = truthcoin::withdrawal(
        &seed,
        Network::Regtest,
        &[truthcoin_utxo(1, 0, 10_000)],
        &withdrawal,
    )?;
    verify_truthcoin(&tx)?;
    anyhow::ensure!(matches!(
        tx.transaction.outputs.0[0].content,
        truthcoin_dc_types::OutputContent::Withdrawal { .. }
    ));
    let min_fee = truthcoin_dc_types::fee::min_tx_fee(&tx.transaction, false)?.to_sat();
    anyhow::ensure!(truthcoin_fee(&tx, 10_000) == min_fee);
    Ok(())
}

fn sell_trade(trader: &truthcoin_dc_types::Address) -> truthcoin::Trade {
    truthcoin::Trade {
        market_id: vec![3; 6],
        legs: vec![truthcoin::Leg {
            outcome_index: 1,
            shares: -5,
        }],
        trader: trader.0.to_vec(),
        max_cost: -100,
        prev_block_hash: vec![4; 32],
        tx_pow_nonce: None,
    }
}

#[test]
fn truthcoin_sell_proves_the_trader() -> anyhow::Result<()> {
    let seed = seed();
    let trader = truthcoin::address(&seed, 0)?;
    let trade = sell_trade(&trader);
    let utxos = [truthcoin_utxo(1, 0, 5_000)];
    anyhow::ensure!(matches!(
        truthcoin::trade(&seed, &utxos, &trade, None),
        Err(Error::TruthcoinActorKey)
    ));
    let tx = truthcoin::trade(
        &seed,
        &utxos,
        &trade,
        Some(truthcoin::Actor { key_index: 0 }),
    )?;
    verify_truthcoin(&tx)?;
    let proof = tx
        .actor_proof
        .as_ref()
        .ok_or(anyhow::anyhow!("no actor proof"))?;
    anyhow::ensure!(truthcoin_dc_types::GetAddress::get_address(proof.as_ref()) == trader);
    anyhow::ensure!(tx.transaction.outputs.is_empty());
    let miner_fee = truthcoin_dc_types::fee::trade_miner_fee(&tx.transaction, true)?.to_sat();
    anyhow::ensure!(miner_fee <= 5_000);

    let own_input = truthcoin::trade(&seed, &[truthcoin_utxo(0, 0, 5_000)], &trade, None)?;
    anyhow::ensure!(own_input.actor_proof.is_none());
    Ok(())
}

fn buy_trade(trader: &truthcoin_dc_types::Address, max_cost: i64) -> truthcoin::Trade {
    truthcoin::Trade {
        legs: vec![truthcoin::Leg {
            outcome_index: 1,
            shares: 5,
        }],
        max_cost,
        ..sell_trade(trader)
    }
}

fn value_of(tx: &truthcoin_dc_types::AuthorizedTransaction, vout: usize) -> u64 {
    truthcoin_dc_types::GetValue::get_value(&tx.transaction.outputs.0[vout]).to_sat()
}

#[test]
fn truthcoin_buy_splits_its_exact_input_and_chains_the_change() -> anyhow::Result<()> {
    use truthcoin_dc_types::transaction::OutPoint;
    let seed = seed();
    let trader = truthcoin::address(&seed, 1)?;
    let change = truthcoin::address(&seed, 2)?;
    let truthcoin::Buy::Split { split, trade } = truthcoin::buy(
        &seed,
        &[truthcoin_utxo(1, 0, 100_000)],
        &buy_trade(&trader, 9_000),
        1,
        1,
        &change.0,
    )?
    else {
        anyhow::bail!("no split");
    };
    verify_truthcoin(&split)?;
    verify_truthcoin(&trade)?;
    let split_txid = split.transaction.txid();
    let trade_fee = truthcoin_dc_types::fee::trade_miner_fee(&trade.transaction, false)?.to_sat();
    let split_fee = truthcoin_dc_types::fee::tx_size(&split.transaction, false)?;
    anyhow::ensure!(split.transaction.outputs.0[0].address == trader);
    anyhow::ensure!(value_of(&split, 0) == 9_000 + trade_fee);
    anyhow::ensure!(split.transaction.outputs.0[1].address == change);
    anyhow::ensure!(value_of(&split, 1) == 100_000 - 9_000 - trade_fee - split_fee);
    let spent: Vec<OutPoint> = trade.transaction.inputs.0.iter().map(|(o, _)| *o).collect();
    anyhow::ensure!(
        spent
            == vec![OutPoint::Regular {
                txid: split_txid,
                vout: 0
            }]
    );
    anyhow::ensure!(trade.transaction.outputs.is_empty());

    let mut split_change = truthcoin_utxo(2, 1, value_of(&split, 1));
    split_change.outpoint = truthcoin::TruthcoinOutPoint::Regular(truthcoin::OutPointRef {
        txid: split_txid.0.to_vec(),
        vout: 1,
    });
    let truthcoin::Buy::Split {
        split: next_split,
        trade: next_trade,
    } = truthcoin::buy(
        &seed,
        &[split_change],
        &buy_trade(&change, 9_000),
        2,
        1,
        &trader.0,
    )?
    else {
        anyhow::bail!("no second split");
    };
    anyhow::ensure!(
        next_split.transaction.inputs.0[0].0
            == OutPoint::Regular {
                txid: split_txid,
                vout: 1
            }
    );
    verify_truthcoin(&next_trade)?;
    Ok(())
}

#[test]
fn truthcoin_buy_spends_an_exact_coin_with_no_split() -> anyhow::Result<()> {
    let seed = seed();
    let trader = truthcoin::address(&seed, 1)?;
    let change = truthcoin::address(&seed, 2)?;
    let buy = buy_trade(&trader, 9_000);
    let truthcoin::Buy::Split { split, .. } = truthcoin::buy(
        &seed,
        &[truthcoin_utxo(1, 0, 100_000)],
        &buy,
        1,
        1,
        &change.0,
    )?
    else {
        anyhow::bail!("no split");
    };
    let coins = [
        truthcoin_utxo(2, 0, 100_000),
        truthcoin_utxo(3, 1, value_of(&split, 0)),
    ];
    let truthcoin::Buy::Exact { coin, trade } =
        truthcoin::buy(&seed, &coins, &buy, 1, 1, &change.0)?
    else {
        anyhow::bail!("a split for an exact coin");
    };
    anyhow::ensure!(coin == 1);
    verify_truthcoin(&trade)?;
    anyhow::ensure!(trade.transaction.inputs.len() == 1);
    Ok(())
}

fn exact_input(trade: &truthcoin::Trade) -> anyhow::Result<u64> {
    let change = truthcoin::address(&seed(), 2)?;
    let truthcoin::Buy::Split { split, .. } = truthcoin::buy(
        &seed(),
        &[truthcoin_utxo(1, 0, 100_000)],
        trade,
        1,
        1,
        &change.0,
    )?
    else {
        anyhow::bail!("no split");
    };
    Ok(value_of(&split, 0))
}

#[test]
fn truthcoin_buy_spends_a_held_coin_last() -> anyhow::Result<()> {
    let seed = seed();
    let trade = buy_trade(&truthcoin::address(&seed, 1)?, 9_000);
    let change = truthcoin::address(&seed, 2)?;
    let held = truthcoin::Utxo {
        held: true,
        ..truthcoin_utxo(3, 1, exact_input(&trade)?)
    };
    let unheld = truthcoin_utxo(1, 0, 100_000);
    let buy = truthcoin::buy(
        &seed,
        &[unheld.clone(), held.clone()],
        &trade,
        1,
        1,
        &change.0,
    )?;
    let truthcoin::Buy::Split { split, .. } = buy else {
        anyhow::bail!("the buy spent the held coin: {buy:?}");
    };
    anyhow::ensure!(split.transaction.inputs.len() == 1);

    let small = truthcoin_utxo(1, 0, 1_000);
    let buy = truthcoin::buy(&seed, &[small, held], &trade, 1, 1, &change.0)?;
    anyhow::ensure!(
        matches!(buy, truthcoin::Buy::Exact { coin: 1, .. }),
        "{buy:?}"
    );
    Ok(())
}

#[test]
fn truthcoin_buy_fees_match_the_signed_buy() -> anyhow::Result<()> {
    let seed = seed();
    let trade = buy_trade(&truthcoin::address(&seed, 1)?, 9_000);
    let change = truthcoin::address(&seed, 2)?;
    let coins: Vec<_> = (0..3).map(|vout| truthcoin_utxo(1, vout, 4_000)).collect();
    let fees = truthcoin::buy_fees(&coins, &trade, 1)?;
    let truthcoin::Buy::Split {
        split,
        trade: signed,
    } = truthcoin::buy(&seed, &coins, &trade, 1, 1, &change.0)?
    else {
        anyhow::bail!("no split");
    };
    let out: u64 = (0..split.transaction.outputs.len())
        .map(|vout| value_of(&split, vout))
        .sum();
    anyhow::ensure!(fees.split_fee_sats == 12_000 - out);
    anyhow::ensure!(
        fees.trade_fee_sats
            == truthcoin_dc_types::fee::trade_miner_fee(&signed.transaction, false)?.to_sat()
    );

    let exact = [truthcoin_utxo(1, 0, exact_input(&trade)?)];
    let fees = truthcoin::buy_fees(&exact, &trade, 1)?;
    anyhow::ensure!(fees.split_fee_sats == 0);
    Ok(())
}

#[test]
fn truthcoin_trade_change_takes_the_fee_of_its_size() -> anyhow::Result<()> {
    let seed = seed();
    let trader = truthcoin::address(&seed, 1)?;
    let trade = truthcoin::Trade {
        legs: vec![truthcoin::Leg {
            outcome_index: 1,
            shares: 5,
        }],
        max_cost: 9_000,
        ..sell_trade(&trader)
    };
    let utxos: Vec<_> = (0..12).map(|vout| truthcoin_utxo(1, vout, 1_000)).collect();
    let tx = truthcoin::trade(&seed, &utxos, &trade, None)?;
    let spent = tx.transaction.inputs.len();
    let coins: Vec<_> = utxos[..spent]
        .iter()
        .map(|u| truthcoin::SpentCoin {
            address: u.address.clone(),
            value_sats: u.value_sats,
        })
        .collect();
    let fee = truthcoin_dc_types::fee::tx_size(&tx.transaction, false)?;
    anyhow::ensure!(fee > truthcoin_dc_types::math::trading::TRADE_MINER_FEE_SATS);
    let change = truthcoin::trade_change(&tx.transaction, &coins)?;
    anyhow::ensure!(change == Some(spent as u64 * 1_000 - fee - 9_000));

    let send = truthcoin_dc_types::Transaction::default();
    anyhow::ensure!(truthcoin::trade_change(&send, &coins)?.is_none());
    Ok(())
}

#[test]
fn truthcoin_trade_pow_nonce_meets_the_market() -> anyhow::Result<()> {
    let trade = sell_trade(&truthcoin::address(&seed(), 0)?);
    let pow = truthcoin::TxPow {
        hash_selector: 0b101,
        ordering: 1,
        difficulty: 8,
    };
    let nonce = truthcoin::trade_pow_nonce(&trade, pow, 0, 1 << 20)?
        .ok_or(anyhow::anyhow!("no nonce in range"))?;
    let data = truthcoin_dc_types::tx_pow::serialize_trade_for_pow(
        &[3; 6],
        &[truthcoin_dc_types::ShareDelta {
            outcome_index: 1,
            shares: -5,
        }],
        &truthcoin::address(&seed(), 0)?,
        -100,
        &truthcoin_dc_types::BlockHash([4; 32]),
    );
    anyhow::ensure!(truthcoin_dc_types::tx_pow::TxPowConfig::from(pow).verify(&data, nonce));
    anyhow::ensure!(truthcoin::trade_pow_nonce(&trade, pow, nonce + 1, 0)?.is_none());
    Ok(())
}

#[test]
fn truthcoin_trade_quote_nets_the_legs() -> anyhow::Result<()> {
    let quote = truthcoin::trade_quote(
        &[0, 0],
        7.0,
        0.005,
        &[truthcoin::Leg {
            outcome_index: 0,
            shares: 10,
        }],
    )?;
    anyhow::ensure!(quote.sell_gross_sats == 0);
    anyhow::ensure!(quote.fee_sats >= 1_000);
    anyhow::ensure!(quote.net_cost_sats == (quote.buy_cost_sats + quote.fee_sats) as i64);
    anyhow::ensure!(quote.new_shares == vec![10, 0]);
    Ok(())
}

#[test]
fn truthcoin_ballot_reveals_its_commitment() -> anyhow::Result<()> {
    let seed = seed();
    let ballot = truthcoin::Ballot {
        voter_key_index: 0,
        voting_period: 4,
        votes: vec![truthcoin::Vote {
            decision_id: vec![0x80, 0x03, 0x00, 0x01],
            value: 1.0,
        }],
    };
    let utxos = [truthcoin_utxo(1, 0, 5_000)];
    let sealed = truthcoin::seal_ballot(&seed, &utxos, &ballot, 1)?;
    verify_truthcoin(&sealed.transaction)?;
    anyhow::ensure!(sealed.transaction.actor_proof.is_some());
    let Some(truthcoin_dc_types::TxData::SubmitBallot { commitment, .. }) =
        &sealed.transaction.transaction.data
    else {
        anyhow::bail!("expected a sealed ballot");
    };
    let reveal = truthcoin::reveal_ballot(&seed, &utxos, &ballot, &sealed.salt, 1)?;
    verify_truthcoin(&reveal)?;
    let Some(truthcoin_dc_types::TxData::RevealBallot {
        voter,
        voting_period,
        votes,
        salt,
    }) = &reveal.transaction.data
    else {
        anyhow::bail!("expected a reveal");
    };
    anyhow::ensure!(
        truthcoin_dc_types::transaction::ballot_commitment(*voter, *voting_period, votes, salt)
            == *commitment
    );
    let voter = truthcoin::address(&seed, 0)?;
    anyhow::ensure!(
        reveal
            .transaction
            .outputs
            .0
            .iter()
            .all(|output| output.address == voter)
    );
    let min_fee = truthcoin_dc_types::fee::min_tx_fee(&reveal.transaction, true)?.to_sat();
    anyhow::ensure!(truthcoin_fee(&reveal, 5_000) == min_fee);
    Ok(())
}

#[test]
fn truthcoin_votecoin_transfer_signs() -> anyhow::Result<()> {
    let seed = seed();
    let tx = truthcoin::transfer_votecoin(
        &seed,
        &[truthcoin_utxo(0, 0, 5_000)],
        &truthcoin::VotecoinTransfer {
            sender_key_index: 0,
            dest: vec![9; 20],
            amount: 250_000,
        },
        1,
    )?;
    verify_truthcoin(&tx)?;
    anyhow::ensure!(tx.actor_proof.is_none());
    anyhow::ensure!(matches!(
        tx.transaction.data,
        Some(truthcoin_dc_types::TxData::TransferReputation {
            amount: truthcoin_dc_types::Votecoin(250_000),
            ..
        })
    ));
    Ok(())
}

#[test]
fn truthcoin_create_market_funds_the_treasury() -> anyhow::Result<()> {
    use truthcoin_dc_types::{
        ClaimDecisionPayload, DecisionClaimEntry, OutputContent,
        decision::{DecisionId, DecisionType},
        market::{DimensionSpec, compute_market_id, generate_market_treasury_address},
    };

    let seed = seed();
    let decision_id = [0x80, 0x03, 0x00, 0x01];
    let claims = ClaimDecisionPayload {
        decision_type: DecisionType::Binary,
        decisions: vec![DecisionClaimEntry {
            decision_id_bytes: decision_id,
            header: "Rain".to_owned(),
            description: "Rain in Oslo".to_owned(),
            option_0_label: None,
            option_1_label: None,
            option_labels: None,
            tags: None,
        }],
    };
    let author = truthcoin::address(&seed, 1)?;
    let created = truthcoin::create_market(
        &seed,
        &[truthcoin_utxo(1, 0, 100_000)],
        &truthcoin::CreateMarket {
            title: "Rain".to_owned(),
            description: "Rain in Oslo".to_owned(),
            dimensions: vec![truthcoin::Dimension::Single(decision_id.to_vec())],
            new_claims: vec![claims],
            beta: None,
            initial_liquidity_sats: Some(20_000),
            trading_fee: None,
            step_fee_sats: None,
            tx_pow: None,
            listing_fees: [(3, 1_000)].into(),
            fee_rate: 1,
            change_address: author.0.to_vec(),
        },
    )?;
    verify_truthcoin(&created.transaction)?;
    let market_id = compute_market_id(
        "Rain",
        "Rain in Oslo",
        &author,
        &[DimensionSpec::Single(DecisionId::from_bytes(decision_id)?)],
    );
    anyhow::ensure!(created.market_id == market_id.as_bytes());
    let outputs = &created.transaction.transaction.outputs.0;
    anyhow::ensure!(outputs[0].address == generate_market_treasury_address(&market_id));
    anyhow::ensure!(matches!(
        outputs[0].content,
        OutputContent::MarketFunds { amount, is_fee: false, .. } if amount.to_sat() == 20_000
    ));
    anyhow::ensure!(matches!(
        outputs[1].content,
        OutputContent::ListingFees { period: 3, .. }
    ));
    let min_fee =
        truthcoin_dc_types::fee::min_tx_fee(&created.transaction.transaction, false)?.to_sat();
    let storage_fee = truthcoin_dc_types::math::markets::market_storage_fee(2);
    anyhow::ensure!(truthcoin_fee(&created.transaction, 100_000) == min_fee + storage_fee);
    Ok(())
}

#[test]
fn truthcoin_amplify_needs_an_author_input() -> anyhow::Result<()> {
    let seed = seed();
    let author = truthcoin::address(&seed, 2)?;
    let amplify = truthcoin::AmplifyBeta {
        market_id: vec![3; 6],
        amount_sats: 1_000,
        market_author: author.0.to_vec(),
    };
    anyhow::ensure!(matches!(
        truthcoin::amplify_beta(&seed, &[truthcoin_utxo(1, 0, 5_000)], &amplify),
        Err(Error::TruthcoinMarketAuthorInput)
    ));
    let tx = truthcoin::amplify_beta(
        &seed,
        &[truthcoin_utxo(1, 0, 50_000), truthcoin_utxo(2, 0, 5_000)],
        &amplify,
    )?;
    anyhow::ensure!(tx.transaction.inputs.len() == 1);
    verify_truthcoin(&tx)?;
    anyhow::ensure!(tx.transaction.outputs.is_empty());
    Ok(())
}

#[test]
fn truthcoin_parse_address_accepts_both_forms() -> anyhow::Result<()> {
    let address = truthcoin::address(&seed(), 1)?;
    let deposit = truthcoin::deposit_address(&address.0)?;
    anyhow::ensure!(deposit.starts_with("s13_"));
    anyhow::ensure!(truthcoin::parse_address(&deposit)? == address);
    anyhow::ensure!(truthcoin::parse_address(&address.as_base58())? == address);
    Ok(())
}

#[test]
fn truthcoin_spends_a_returned_withdrawal() -> anyhow::Result<()> {
    use truthcoin_dc_types::{Output, OutputContent, PointedOutput, hash};

    let seed = seed();
    let mainchain_address = "bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080";
    let mut utxo = truthcoin_utxo(1, 0, 6_000);
    utxo.outpoint = truthcoin::TruthcoinOutPoint::UnsuccessfulWithdrawal {
        m6id: vec![5; 32],
        height: 7,
        vout: 0,
    };
    utxo.withdrawal = Some(truthcoin::UtxoWithdrawal {
        mainchain_address: mainchain_address.to_owned(),
        mainchain_fee_sats: 1_000,
    });
    let own = truthcoin::address(&seed, 1)?;
    let tx = truthcoin::transfer(
        &seed,
        std::slice::from_ref(&utxo),
        &[truthcoin::Recipient {
            address: own.0.to_vec(),
            value_sats: 5_500,
        }],
        1,
        &own.0,
    )?;
    verify_truthcoin(&tx)?;
    let node_output = PointedOutput {
        outpoint: tx.transaction.inputs.0[0].0,
        output: Output {
            address: own,
            content: OutputContent::Withdrawal {
                value: bitcoin::Amount::from_sat(5_000),
                main_fee: bitcoin::Amount::from_sat(1_000),
                main_address: mainchain_address.parse()?,
            },
        },
    };
    anyhow::ensure!(tx.transaction.inputs.0[0].1 == hash(&node_output));
    Ok(())
}

#[test]
fn thunder_spends_a_returned_withdrawal() -> anyhow::Result<()> {
    use thunder_types::{Output, OutputContent, PointedOutput, hash};

    let seed = seed();
    let mainchain_address = "bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080";
    let mut utxo = thunder_utxo(1, 0, 6_000);
    utxo.outpoint = thunder::ThunderOutPoint::UnsuccessfulWithdrawal {
        m6id: vec![5; 32],
        height: 7,
        vout: 0,
    };
    utxo.withdrawal = Some(thunder::UtxoWithdrawal {
        mainchain_address: mainchain_address.to_owned(),
        mainchain_fee_sats: 1_000,
    });
    let own = thunder::address(&seed, 1)?;
    let tx = thunder::transfer(
        &seed,
        std::slice::from_ref(&utxo),
        &[thunder::Recipient {
            address: own.0.to_vec(),
            value_sats: 5_500,
        }],
        500,
        &own.0,
    )?;
    verify_thunder(&tx)?;
    let node_output = PointedOutput {
        outpoint: tx.transaction.inputs.0[0].0,
        output: Output {
            address: own,
            content: OutputContent::Withdrawal {
                value: bitcoin::Amount::from_sat(5_000),
                main_fee: bitcoin::Amount::from_sat(1_000),
                main_address: mainchain_address.parse()?,
            },
        },
    };
    anyhow::ensure!(tx.transaction.inputs.0[0].1 == hash(&node_output));
    Ok(())
}

use coinshift_types::GetValue as _;

fn coinshift_utxo(address_index: u32, vout: u32, value_sats: u64) -> coinshift::Utxo {
    coinshift::Utxo {
        outpoint: thunder::ThunderOutPoint::Regular(thunder::OutPointRef {
            txid: vec![1; 32],
            vout,
        }),
        address: coinshift::address(&seed(), address_index)
            .unwrap()
            .0
            .to_vec(),
        value_sats,
        address_index,
        withdrawal: None,
        swap_id: None,
    }
}

fn verify_coinshift(tx: &coinshift_types::AuthorizedTransaction) -> anyhow::Result<()> {
    use coinshift_types::authorization::{BatchVerificationContext, verify_authorized_transaction};
    let json = serde_json::to_vec(tx)?;
    let parsed: coinshift_types::AuthorizedTransaction = serde_json::from_slice(&json)?;
    let ctxt = BatchVerificationContext::new(&mut rand::rng());
    verify_authorized_transaction(&ctxt, &parsed)?;
    Ok(())
}

const L1_RECIPIENT: &str = "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx";

fn create_swap(utxos: &[coinshift::Utxo]) -> Result<coinshift::CreatedSwap, Error> {
    coinshift::swap_create(
        &seed(),
        Network::Signet,
        utxos,
        &coinshift::SwapCreate {
            l1_recipient_address: L1_RECIPIENT.to_owned(),
            l1_amount_sats: 20_000,
            l2_amount_sats: 8_000,
            required_confirmations: None,
            fee_sats: 100,
            change_address: coinshift::address(&seed(), 4).unwrap().0.to_vec(),
        },
    )
}

fn escrow_of(created: &coinshift::CreatedSwap) -> Vec<coinshift::EscrowUtxo> {
    let output = &created.transaction.transaction.outputs.0[0];
    vec![coinshift::EscrowUtxo {
        outpoint: thunder::ThunderOutPoint::Regular(thunder::OutPointRef {
            txid: created.transaction.transaction.txid().0.to_vec(),
            vout: 0,
        }),
        address: output.address.0.to_vec(),
        value_sats: output.get_value().to_sat(),
        swap_id: created.swap_id.0.to_vec(),
    }]
}

/// A signed L1 payment to `L1_RECIPIENT` with the commitment of `swap_id` and `claimer`.
fn l1_payment(swap_id: &[u8], claimer: &[u8]) -> anyhow::Result<Vec<u8>> {
    let account = account(Network::Signet);
    let funding = funding_tx(&account, &[50_000]);
    let built = deposit::build_send(
        &account,
        &utxos(&funding),
        &[],
        &[l1::Recipient {
            address: L1_RECIPIENT.to_owned(),
            value_sats: 20_000,
        }],
        1.0,
        0,
        Some(&coinshift::payment_commitment(swap_id, claimer)?),
    )?;
    Ok(l1::sign(&built.psbt, &seed(), &[serialize(&funding)])?)
}

#[test]
fn coinshift_addresses_use_node_key_indexes() -> anyhow::Result<()> {
    let view = view(Network::Signet);
    anyhow::ensure!(view.coinshift_addresses.is_empty());
    for position in 0..3 {
        let key = coinshift_types::bip32::derive_signing_key(seed().as_slice(), position + 1)?;
        let expected = coinshift_types::authorization::get_address(key.into());
        let address = coinshift::address(&seed(), position)?;
        anyhow::ensure!(address == expected);
        anyhow::ensure!(
            address.0.as_slice() != view.thunder_addresses[position as usize].as_slice()
        );
    }
    let mut stored = view.clone();
    stored.coinshift_addresses = vec![coinshift::address(&seed(), 0)?.0.to_vec()];
    let decoded = WalletView::decode(stored.encode_to_vec().as_slice())?;
    anyhow::ensure!(decoded.coinshift_addresses == stored.coinshift_addresses);
    Ok(())
}

#[test]
fn coinshift_parse_address_accepts_both_forms() -> anyhow::Result<()> {
    let address = coinshift::address(&seed(), 0)?;
    let deposit = coinshift::deposit_address(&address.0)?;
    anyhow::ensure!(deposit.starts_with("s15_"));
    anyhow::ensure!(coinshift::parse_address(&deposit)? == address);
    anyhow::ensure!(coinshift::parse_address(&address.as_base58())? == address);
    let mut bad_checksum = deposit.clone();
    let last = bad_checksum.pop().unwrap_or_default();
    bad_checksum.push(if last == '0' { '1' } else { '0' });
    anyhow::ensure!(matches!(
        coinshift::parse_address(&bad_checksum),
        Err(Error::CoinshiftParseAddress(_))
    ));
    Ok(())
}

#[test]
fn coinshift_transfer_signs_with_change() -> anyhow::Result<()> {
    let seed = seed();
    let change = coinshift::address(&seed, 2)?;
    let dest = [9u8; 20];
    let tx = coinshift::transfer(
        &seed,
        &[coinshift_utxo(0, 0, 6_000), coinshift_utxo(1, 1, 5_000)],
        &[coinshift::Recipient {
            address: dest.to_vec(),
            value_sats: 10_000,
        }],
        300,
        &change.0,
    )?;
    verify_coinshift(&tx)?;
    let outputs = &tx.transaction.outputs.0;
    anyhow::ensure!(outputs.len() == 2);
    anyhow::ensure!(outputs[0].address.0 == dest);
    anyhow::ensure!(outputs[0].get_value().to_sat() == 10_000);
    anyhow::ensure!(outputs[1].address == change);
    anyhow::ensure!(outputs[1].get_value().to_sat() == 700);
    anyhow::ensure!(tx.transaction.data == coinshift_types::TxData::Regular);
    Ok(())
}

#[test]
fn coinshift_transfer_rejects_bad_inputs() -> anyhow::Result<()> {
    let seed = seed();
    let own = coinshift::address(&seed, 0)?.0;
    let recipient = || coinshift::Recipient {
        address: own.to_vec(),
        value_sats: 1_000,
    };
    let mut wrong_index = coinshift_utxo(0, 0, 6_000);
    wrong_index.address_index = 1;
    anyhow::ensure!(matches!(
        coinshift::transfer(&seed, &[wrong_index], &[recipient()], 1, &own),
        Err(Error::CoinshiftAddressMismatch { input: 0 })
    ));
    let mut escrow = coinshift_utxo(0, 0, 6_000);
    escrow.swap_id = Some(vec![3; 32]);
    anyhow::ensure!(matches!(
        coinshift::transfer(&seed, &[escrow], &[recipient()], 1, &own),
        Err(Error::CoinshiftEscrowInput { input: 0 })
    ));
    anyhow::ensure!(matches!(
        coinshift::transfer(
            &seed,
            &[coinshift_utxo(0, 0, 1_000)],
            &[recipient()],
            1,
            &own
        ),
        Err(Error::InsufficientFunds {
            available_sats: 1_000,
            needed_sats: 1_001
        })
    ));
    anyhow::ensure!(matches!(
        coinshift::transfer(&seed, &[], &[recipient()], 1, &own),
        Err(Error::NoInputs)
    ));
    Ok(())
}

#[test]
fn coinshift_withdrawal_signs() -> anyhow::Result<()> {
    let seed = seed();
    let change = coinshift::address(&seed, 1)?;
    let mainchain_address = "bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080";
    let withdrawal = coinshift::Withdrawal {
        mainchain_address: mainchain_address.to_owned(),
        amount_sats: 5_000,
        fee_sats: 100,
        mainchain_fee_sats: 1_000,
        change_address: change.0.to_vec(),
    };
    let tx = coinshift::withdrawal(
        &seed,
        Network::Regtest,
        &[coinshift_utxo(0, 0, 10_000)],
        &withdrawal,
    )?;
    verify_coinshift(&tx)?;
    let outputs = &tx.transaction.outputs.0;
    anyhow::ensure!(outputs.len() == 2);
    let coinshift_types::OutputContent::Withdrawal {
        value, main_fee, ..
    } = &outputs[0].content
    else {
        anyhow::bail!("expected a withdrawal");
    };
    anyhow::ensure!(value.to_sat() == 5_000 && main_fee.to_sat() == 1_000);
    anyhow::ensure!(outputs[1].get_value().to_sat() == 3_900);
    anyhow::ensure!(matches!(
        coinshift::withdrawal(
            &seed,
            Network::Signet,
            &[coinshift_utxo(0, 0, 10_000)],
            &withdrawal
        ),
        Err(Error::AddressNetwork(_))
    ));
    Ok(())
}

#[test]
fn coinshift_swap_create_locks_the_escrow() -> anyhow::Result<()> {
    let created = create_swap(&[coinshift_utxo(1, 0, 5_000), coinshift_utxo(0, 1, 6_000)])?;
    verify_coinshift(&created.transaction)?;
    let creator = coinshift::address(&seed(), 1)?;
    let expected_id = coinshift_types::SwapId::from_l2_to_l1(
        L1_RECIPIENT,
        bitcoin::Amount::from_sat(20_000),
        &creator,
        None,
    );
    anyhow::ensure!(created.swap_id == expected_id);
    let tx = &created.transaction.transaction;
    let outputs = &tx.outputs.0;
    anyhow::ensure!(outputs.len() == 2);
    anyhow::ensure!(outputs[0].address == creator);
    anyhow::ensure!(
        outputs[0].content
            == coinshift_types::OutputContent::SwapPending {
                value: bitcoin::Amount::from_sat(8_000),
                swap_id: expected_id.0,
            }
    );
    anyhow::ensure!(outputs[1].address == coinshift::address(&seed(), 4)?);
    anyhow::ensure!(outputs[1].get_value().to_sat() == 2_900);
    anyhow::ensure!(
        tx.data
            == coinshift_types::TxData::SwapCreate {
                swap_id: expected_id.0,
                parent_chain: coinshift_types::ParentChainType::Signet,
                l1_txid_bytes: vec![0; 32],
                required_confirmations: 3,
                l2_recipient: None,
                l2_amount: 8_000,
                l1_recipient_address: L1_RECIPIENT.to_owned(),
                l1_amount: 20_000,
            }
    );
    Ok(())
}

#[test]
fn coinshift_swap_create_rejects_bad_swaps() -> anyhow::Result<()> {
    let swap = |network, l1_recipient_address: &str, l2_amount_sats| {
        coinshift::swap_create(
            &seed(),
            network,
            &[coinshift_utxo(0, 0, 10_000)],
            &coinshift::SwapCreate {
                l1_recipient_address: l1_recipient_address.to_owned(),
                l1_amount_sats: 20_000,
                l2_amount_sats,
                required_confirmations: Some(1),
                fee_sats: 100,
                change_address: vec![0; 20],
            },
        )
    };
    anyhow::ensure!(matches!(
        swap(Network::ECash, L1_RECIPIENT, 1_000),
        Err(Error::CoinshiftNetwork("ecash"))
    ));
    anyhow::ensure!(matches!(
        swap(
            Network::Signet,
            "bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4",
            1_000
        ),
        Err(Error::AddressNetwork(_))
    ));
    anyhow::ensure!(matches!(
        swap(Network::Signet, L1_RECIPIENT, 0),
        Err(Error::CoinshiftSwapAmount)
    ));
    anyhow::ensure!(matches!(
        swap(Network::Signet, L1_RECIPIENT, 10_000),
        Err(Error::InsufficientFunds { .. })
    ));
    Ok(())
}

#[test]
fn coinshift_swap_accept_spends_a_claimer_input() -> anyhow::Result<()> {
    let claimer = coinshift::address(&seed(), 0)?;
    let accept = |utxos: &[coinshift::Utxo]| {
        coinshift::swap_accept(
            &seed(),
            utxos,
            &coinshift::SwapAccept {
                swap_id: vec![5; 32],
                claimer: claimer.0.to_vec(),
                fee_sats: 100,
                change_address: claimer.0.to_vec(),
            },
        )
    };
    let tx = accept(&[coinshift_utxo(0, 0, 1_000)])?;
    verify_coinshift(&tx)?;
    anyhow::ensure!(
        tx.transaction.data
            == coinshift_types::TxData::SwapAccept {
                swap_id: [5; 32],
                l2_claimer_address: claimer,
            }
    );
    let outputs = &tx.transaction.outputs.0;
    anyhow::ensure!(outputs.len() == 1 && outputs[0].get_value().to_sat() == 900);
    anyhow::ensure!(
        accept(&[coinshift_utxo(0, 0, 100)])?
            .transaction
            .outputs
            .0
            .is_empty()
    );
    anyhow::ensure!(matches!(
        accept(&[coinshift_utxo(1, 0, 1_000)]),
        Err(Error::CoinshiftClaimerInput)
    ));
    Ok(())
}

#[test]
fn coinshift_payment_commitment_bytes() -> anyhow::Result<()> {
    let claimer = [7u8; 20];
    let data = coinshift::payment_commitment(&[5; 32], &claimer)?;
    anyhow::ensure!(data.len() == 56);
    anyhow::ensure!(data[..4] == *b"CSFT");
    anyhow::ensure!(data[4..36] == [5; 32]);
    anyhow::ensure!(data[36..] == claimer);
    anyhow::ensure!(matches!(
        coinshift::payment_commitment(&[5; 31], &claimer),
        Err(Error::HashLength {
            field: "swapId",
            len: 31
        })
    ));
    Ok(())
}

#[test]
fn coinshift_swap_claim_pays_the_claimer() -> anyhow::Result<()> {
    let created = create_swap(&[coinshift_utxo(1, 0, 10_000)])?;
    let escrow = escrow_of(&created);
    let claimer = coinshift::address(&seed(), 2)?;
    let raw_tx = l1_payment(&created.swap_id.0, &claimer.0)?;
    let claim = |claimer_address_index, raw_tx: &[u8]| coinshift::SwapClaim {
        swap_id: created.swap_id.0.to_vec(),
        claimer: claimer.0.to_vec(),
        claimer_address_index,
        merkle_block: vec![1, 2, 3],
        raw_tx: raw_tx.to_vec(),
    };
    let tx = coinshift::swap_claim(&seed(), &escrow, &claim(2, &raw_tx))?;
    verify_coinshift(&tx)?;
    let outputs = &tx.transaction.outputs.0;
    anyhow::ensure!(outputs.len() == 1);
    anyhow::ensure!(outputs[0].address == claimer);
    anyhow::ensure!(
        outputs[0].content
            == coinshift_types::OutputContent::Value(bitcoin::Amount::from_sat(8_000))
    );
    let coinshift_types::TxData::SwapClaim {
        swap_id,
        l2_claimer_address,
        proof_data: Some(proof_data),
    } = &tx.transaction.data
    else {
        anyhow::bail!("expected a claim with a proof");
    };
    anyhow::ensure!(*swap_id == created.swap_id.0);
    anyhow::ensure!(*l2_claimer_address == Some(claimer));
    let proof = coinshift_types::l1_proof::L1PaymentProof::from_bytes(proof_data)?;
    anyhow::ensure!(
        proof == coinshift_types::l1_proof::L1PaymentProof::new(vec![1, 2, 3], raw_tx.clone())
    );

    anyhow::ensure!(matches!(
        coinshift::swap_claim(&seed(), &escrow, &claim(1, &raw_tx)),
        Err(Error::CoinshiftClaimerKey)
    ));
    let other_payment = l1_payment(&created.swap_id.0, &coinshift::address(&seed(), 1)?.0)?;
    anyhow::ensure!(matches!(
        coinshift::swap_claim(&seed(), &escrow, &claim(2, &other_payment)),
        Err(Error::CoinshiftCommitment)
    ));
    let mut other_swap = escrow_of(&created);
    other_swap[0].swap_id = vec![6; 32];
    anyhow::ensure!(matches!(
        coinshift::swap_claim(&seed(), &other_swap, &claim(2, &raw_tx)),
        Err(Error::CoinshiftEscrowSwap { input: 0 })
    ));
    Ok(())
}

#[test]
fn coinshift_utxo_swap_id_is_optional() -> anyhow::Result<()> {
    let outpoint = r#"{"regular":{"txid":[1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1],"vout":0}}"#;
    let own: coinshift::Utxo = serde_json::from_str(&format!(
        r#"{{"outpoint":{outpoint},"address":[0],"valueSats":1,"addressIndex":0}}"#
    ))?;
    anyhow::ensure!(own.swap_id.is_none());
    let escrow: coinshift::Utxo = serde_json::from_str(&format!(
        r#"{{"outpoint":{outpoint},"address":[0],"valueSats":1,"addressIndex":0,"swapId":[5]}}"#
    ))?;
    anyhow::ensure!(escrow.swap_id == Some(vec![5]));
    Ok(())
}

#[test]
fn coinshift_swap_cancel_refunds_the_creator() -> anyhow::Result<()> {
    let created = create_swap(&[coinshift_utxo(1, 0, 10_000)])?;
    let escrow = escrow_of(&created);
    let refund = coinshift::address(&seed(), 3)?;
    let cancel = |creator_address_index, fee_sats| coinshift::SwapCancel {
        swap_id: created.swap_id.0.to_vec(),
        creator_address_index,
        fee_sats,
        refund_address: refund.0.to_vec(),
    };
    let tx = coinshift::swap_cancel(&seed(), &escrow, &cancel(1, 100))?;
    verify_coinshift(&tx)?;
    anyhow::ensure!(
        tx.transaction.data
            == coinshift_types::TxData::SwapCancel {
                swap_id: created.swap_id.0
            }
    );
    let outputs = &tx.transaction.outputs.0;
    anyhow::ensure!(outputs.len() == 1);
    anyhow::ensure!(outputs[0].address == refund);
    anyhow::ensure!(outputs[0].get_value().to_sat() == 7_900);
    anyhow::ensure!(matches!(
        coinshift::swap_cancel(&seed(), &escrow, &cancel(0, 100)),
        Err(Error::CoinshiftEscrowCreator { input: 0 })
    ));
    anyhow::ensure!(matches!(
        coinshift::swap_cancel(&seed(), &escrow, &cancel(1, 9_000)),
        Err(Error::InsufficientFunds { .. })
    ));
    anyhow::ensure!(matches!(
        coinshift::swap_cancel(&seed(), &[], &cancel(1, 100)),
        Err(Error::NoInputs)
    ));
    Ok(())
}

fn bitnames_utxo(key_index: u32, vout: u32, value_sats: u64) -> bitnames::Utxo {
    bitnames::Utxo {
        outpoint: thunder::ThunderOutPoint::Regular(thunder::OutPointRef {
            txid: vec![9; 32],
            vout,
        }),
        address: bitnames::address(&seed(), key_index).unwrap().0.to_vec(),
        value_sats,
        key_index,
        site_origin: None,
        site_slot: None,
    }
}

fn verify_bitnames(
    tx: &plain_bitnames_types::AuthorizedTransaction,
) -> anyhow::Result<plain_bitnames_types::AuthorizedTransaction> {
    let json = serde_json::to_vec(tx)?;
    let parsed: plain_bitnames_types::AuthorizedTransaction = serde_json::from_slice(&json)?;
    let ctxt = plain_bitnames_types::authorization::BatchVerificationContext::new(&mut rand::rng());
    plain_bitnames_types::authorization::verify_authorized_transaction(&ctxt, &parsed)?;
    anyhow::ensure!(parsed.transaction.txid() == tx.transaction.txid());
    Ok(parsed)
}

fn bitnames_value(output: &plain_bitnames_types::Output) -> Option<u64> {
    match output.content {
        plain_bitnames_types::OutputContent::Bitcoin(v) => Some(v.0.to_sat()),
        _ => None,
    }
}

#[test]
fn bitnames_addresses_are_stable() -> anyhow::Result<()> {
    let address = bitnames::address(&seed(), 0)?;
    anyhow::ensure!(
        address
            == plain_bitnames_types::authorization::get_address(
                (&plain_bitnames_types::bip32::derive_signing_key(seed().as_slice(), 0)?).into()
            )
    );
    anyhow::ensure!(address.to_string() == BITNAMES_ADDRESS_0, "{address}");
    let deposit = bitnames::deposit_address(&address.0)?;
    anyhow::ensure!(deposit.starts_with("s2_"));
    anyhow::ensure!(bitnames::parse_address(&deposit)? == address);
    anyhow::ensure!(bitnames::parse_address(&address.to_string())? == address);
    anyhow::ensure!(bitnames::parse_address(&format!("{deposit}0")).is_err());
    Ok(())
}

const BITNAMES_ADDRESS_0: &str = "SSnQgXNf4FW9TCH1S3Q72xDhoAH";

#[test]
fn bitnames_claim_presigns_the_registration() -> anyhow::Result<()> {
    use plain_bitnames_types::{OutPoint, OutputContent, TxData, reservation};

    let claim = bitnames::Claim {
        name: "dave".to_owned(),
        key_index: 3,
        fee_sats: 1_000,
        paymail_fee_sats: Some(1_000),
    };
    let utxos = [bitnames_utxo(0, 0, 6_000), bitnames_utxo(1, 1, 4_000)];
    let claimed = bitnames::claim(&seed(), &utxos, &claim)?;
    let owner = bitnames::address(&seed(), 3)?;
    anyhow::ensure!(claimed.name_hash == *blake3::hash(b"dave").as_bytes());

    let reservation = verify_bitnames(&claimed.reservation)?;
    let registration = verify_bitnames(&claimed.registration)?;
    let reservation_txid = reservation.transaction.txid();
    anyhow::ensure!(reservation.transaction.inputs.len() == 2);
    let outputs = reservation.transaction.outputs.as_slice();
    anyhow::ensure!(outputs.len() == 2);
    anyhow::ensure!(outputs[0].address == owner && bitnames_value(&outputs[0]) == Some(9_000));
    anyhow::ensure!(
        outputs[1].address == owner
            && matches!(outputs[1].content, OutputContent::BitNameReservation)
    );

    let inputs: Vec<OutPoint> = registration.transaction.inputs.iter().copied().collect();
    anyhow::ensure!(
        inputs
            == [
                OutPoint::Regular {
                    txid: reservation_txid,
                    vout: 0
                },
                OutPoint::Regular {
                    txid: reservation_txid,
                    vout: 1
                },
            ]
    );
    anyhow::ensure!(
        registration
            .authorizations
            .iter()
            .all(|a| plain_bitnames_types::authorization::get_address(a.verifying_key) == owner)
    );
    let outputs = registration.transaction.outputs.as_slice();
    anyhow::ensure!(bitnames_value(&outputs[0]) == Some(8_000));
    anyhow::ensure!(
        outputs[1].address == owner && matches!(outputs[1].content, OutputContent::BitName)
    );
    anyhow::ensure!(
        registration.transaction.implied_reservation_commitment()
            == reservation.transaction.reservation_commitment()
    );
    let Some(TxData::BitNameRegistration {
        bitname_data,
        revealed_nonce,
        ..
    }) = &registration.transaction.data
    else {
        anyhow::bail!("not a registration");
    };
    let key = plain_bitnames_types::bip32::derive_signing_key(seed().as_slice(), 3)?;
    anyhow::ensure!(*revealed_nonce == reservation::nonce(key, &claimed.name_hash));
    let xpubkey = bitname_data
        .xpubkey
        .as_ref()
        .ok_or_else(|| anyhow::anyhow!("no xpubkey"))?;
    anyhow::ensure!(
        bitnames::encryption_xpubkey(&seed(), 3)?[..32] == *xpubkey.pubkey.compress().0.as_bytes()
    );
    anyhow::ensure!(bitname_data.paymail_fee_sats == Some(1_000));

    let again = bitnames::claim(&seed(), &utxos, &claim)?;
    anyhow::ensure!(again.reservation.transaction.txid() == reservation_txid);
    Ok(())
}

#[test]
fn bitnames_registration_json_form() -> anyhow::Result<()> {
    let claim = bitnames::Claim {
        name: "dave".to_owned(),
        key_index: 0,
        fee_sats: 500,
        paymail_fee_sats: None,
    };
    let claimed = bitnames::claim(&seed(), &[bitnames_utxo(0, 0, 1_000)], &claim)?;
    let json: serde_json::Value = serde_json::to_value(&claimed.registration)?;
    let keys: Vec<&str> = json
        .as_object()
        .unwrap()
        .keys()
        .map(String::as_str)
        .collect();
    anyhow::ensure!(keys == ["authorizations", "transaction"], "{keys:?}");
    let auths = json["authorizations"].as_array().unwrap();
    anyhow::ensure!(auths.len() == 2);
    anyhow::ensure!(auths[0]["verifying_key"].is_string() && auths[0]["signature"].is_string());
    let tx = &json["transaction"];
    let reservation_txid = hex(&claimed.reservation.transaction.txid().0);
    anyhow::ensure!(
        tx["inputs"][0]["Regular"]["txid"] == reservation_txid.as_str(),
        "{tx}"
    );
    anyhow::ensure!(tx["inputs"][1]["Regular"]["vout"] == 1);
    anyhow::ensure!(
        tx["outputs"].as_array().unwrap().len() == 1,
        "no change at zero"
    );
    anyhow::ensure!(tx["outputs"][0]["content"] == "BitName");
    let data = &tx["data"]["BitNameRegistration"];
    anyhow::ensure!(
        data["name_hash"] == hex(blake3::hash(b"dave").as_bytes()).as_str(),
        "{data}"
    );
    anyhow::ensure!(data["revealed_nonce"].as_str().map(str::len) == Some(64));
    anyhow::ensure!(data["bitname_data"]["paymail_fee_sats"].is_null(), "{data}");
    Ok(())
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

#[test]
fn bitnames_claim_rejects_bad_input() -> anyhow::Result<()> {
    let claim = bitnames::Claim {
        name: "dave".to_owned(),
        key_index: 0,
        fee_sats: 1_000,
        paymail_fee_sats: Some(1_000),
    };
    let err = bitnames::claim(&seed(), &[bitnames_utxo(0, 0, 1_500)], &claim).unwrap_err();
    anyhow::ensure!(
        matches!(
            err,
            Error::InsufficientFunds {
                needed_sats: 2_000,
                ..
            }
        ),
        "{err}"
    );
    let mut stolen = bitnames_utxo(0, 0, 9_000);
    stolen.key_index = 1;
    let err = bitnames::claim(&seed(), &[stolen], &claim).unwrap_err();
    anyhow::ensure!(
        matches!(err, Error::BitNamesAddressMismatch { input: 0 }),
        "{err}"
    );
    let empty = bitnames::Claim {
        name: String::new(),
        ..claim
    };
    anyhow::ensure!(bitnames::claim(&seed(), &[bitnames_utxo(0, 0, 9_000)], &empty).is_err());
    Ok(())
}

#[test]
fn bitnames_transfer_keeps_the_memo() -> anyhow::Result<()> {
    let to = bitnames::address(&seed(), 7)?;
    let change = bitnames::address(&seed(), 8)?;
    let tx = bitnames::transfer(
        &seed(),
        &[bitnames_utxo(0, 0, 5_000)],
        &[bitnames::Recipient {
            address: to.0.to_vec(),
            value_sats: 1_500,
            memo: Some(b"hi".to_vec()),
        }],
        100,
        &change.0,
    )?;
    let tx = verify_bitnames(&tx)?;
    let outputs = tx.transaction.outputs.as_slice();
    anyhow::ensure!(outputs[0].address == to && outputs[0].memo == b"hi");
    anyhow::ensure!(outputs[1].address == change && bitnames_value(&outputs[1]) == Some(3_400));
    Ok(())
}

#[test]
fn bitnames_update_spends_the_name() -> anyhow::Result<()> {
    use plain_bitnames_types::{OutputContent, TxData, Update};

    let owner = bitnames::address(&seed(), 2)?;
    let name_utxo = bitnames::NameUtxo {
        outpoint: thunder::ThunderOutPoint::Regular(thunder::OutPointRef {
            txid: vec![4; 32],
            vout: 1,
        }),
        address: owner.0.to_vec(),
        key_index: 2,
    };
    let data = bitnames::DataUpdate {
        socket_addr_v6: bitnames::FieldUpdate::Set("[2001:db8::1]:6002".to_owned()),
        paymail_fee_sats: bitnames::FieldUpdate::Set(1_500),
        commitment: bitnames::FieldUpdate::Delete,
        ..Default::default()
    };
    let tx = bitnames::update(
        &seed(),
        &name_utxo,
        &[bitnames_utxo(0, 0, 1_000)],
        data,
        310,
        &owner.0,
    )?;
    let tx = verify_bitnames(&tx)?;
    anyhow::ensure!(tx.transaction.inputs.len() == 2);
    let outputs = tx.transaction.outputs.as_slice();
    anyhow::ensure!(
        outputs[0].address == owner && matches!(outputs[0].content, OutputContent::BitName)
    );
    anyhow::ensure!(bitnames_value(&outputs[1]) == Some(690));
    let Some(TxData::BitNameUpdate(updates)) = &tx.transaction.data else {
        anyhow::bail!("not an update");
    };
    anyhow::ensure!(matches!(updates.paymail_fee_sats, Update::Set(1_500)));
    anyhow::ensure!(matches!(updates.commitment, Update::Delete));
    anyhow::ensure!(matches!(updates.socket_addr_v4, Update::Retain));
    let bad = bitnames::DataUpdate {
        socket_addr_v4: bitnames::FieldUpdate::Set("nope".to_owned()),
        ..Default::default()
    };
    anyhow::ensure!(
        bitnames::update(
            &seed(),
            &name_utxo,
            &[bitnames_utxo(0, 0, 1_000)],
            bad,
            310,
            &owner.0
        )
        .is_err()
    );
    Ok(())
}

#[test]
fn bitnames_messages_round_trip() -> anyhow::Result<()> {
    let xpubkey = bitnames::encryption_xpubkey(&seed(), 5)?;
    let ciphertext = bitnames::encrypt(&xpubkey, b"hello dave")?;
    anyhow::ensure!(bitnames::decrypt(&seed(), 5, &ciphertext)? == b"hello dave");
    anyhow::ensure!(bitnames::decrypt(&seed(), 6, &ciphertext).is_err());
    anyhow::ensure!(bitnames::encrypt(&xpubkey[..32], b"x").is_err());
    Ok(())
}

#[test]
fn bitnames_withdrawal_signs() -> anyhow::Result<()> {
    use plain_bitnames_types::OutputContent;

    let change = bitnames::address(&seed(), 1)?;
    let mainchain_address = "bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080";
    let tx = bitnames::withdrawal(
        &seed(),
        Network::Regtest,
        &[bitnames_utxo(0, 0, 10_000)],
        &bitnames::Withdrawal {
            mainchain_address: mainchain_address.to_owned(),
            amount_sats: 5_000,
            fee_sats: 100,
            mainchain_fee_sats: 1_000,
            change_address: change.0.to_vec(),
        },
    )?;
    let tx = verify_bitnames(&tx)?;
    let outputs = tx.transaction.outputs.as_slice();
    anyhow::ensure!(outputs.len() == 2);
    let OutputContent::Withdrawal(w) = &outputs[0].content else {
        anyhow::bail!("expected a withdrawal");
    };
    anyhow::ensure!(w.value.to_sat() == 5_000 && w.main_fee.to_sat() == 1_000);
    anyhow::ensure!(w.main_address.assume_checked_ref().to_string() == mainchain_address);
    anyhow::ensure!(bitnames_value(&outputs[1]) == Some(3_900));
    anyhow::ensure!(
        bitnames::withdrawal(
            &seed(),
            Network::Signet,
            &[bitnames_utxo(0, 0, 10_000)],
            &bitnames::Withdrawal {
                mainchain_address: mainchain_address.to_owned(),
                amount_sats: 5_000,
                fee_sats: 100,
                mainchain_fee_sats: 1_000,
                change_address: change.0.to_vec(),
            },
        )
        .is_err()
    );
    Ok(())
}

#[test]
fn bitnames_message_signature_round_trip() -> anyhow::Result<()> {
    let auth = bitnames::sign_message(&seed(), 3, "bitnames-message:{}")?;
    let json: serde_json::Value = serde_json::from_slice(&auth)?;
    anyhow::ensure!(json["verifying_key"].is_string() && json["signature"].is_string());
    anyhow::ensure!(
        bitnames::verify_message(&auth, "bitnames-message:{}")? == bitnames::address(&seed(), 3)?
    );
    anyhow::ensure!(bitnames::verify_message(&auth, "bitnames-message:{ }").is_err());
    Ok(())
}

#[test]
fn bitnames_secret_decrypts() -> anyhow::Result<()> {
    let ciphertext = bitnames::encrypt(&bitnames::encryption_xpubkey(&seed(), 5)?, b"hi")?;
    let secret = bitnames::encryption_secret(&seed(), 5)?;
    anyhow::ensure!(bitnames::decrypt_with(&secret, &ciphertext)? == b"hi");
    let other = bitnames::encryption_secret(&seed(), 6)?;
    anyhow::ensure!(bitnames::decrypt_with(&other, &ciphertext).is_err());
    anyhow::ensure!(bitnames::decrypt_with(&secret[..31], &ciphertext).is_err());
    Ok(())
}

#[test]
fn bitnames_signs_with_keys_and_no_seed() -> anyhow::Result<()> {
    let keys = bitnames::SigningKeys(
        bitnames::signing_keys(&seed(), &[0, 3])?
            .into_iter()
            .map(|(key_index, key)| bitnames::IndexedKey { key_index, key })
            .collect(),
    );
    anyhow::ensure!(keys.0.iter().all(|k| k.key.len() == 32));
    let to = bitnames::address(&seed(), 7)?;
    let tx = bitnames::transfer(
        &keys,
        &[bitnames_utxo(0, 0, 5_000)],
        &[bitnames::Recipient {
            address: to.0.to_vec(),
            value_sats: 500,
            memo: Some(b"m".to_vec()),
        }],
        100,
        &to.0,
    )?;
    verify_bitnames(&tx)?;
    let auth = bitnames::sign_message(&keys, 3, "hi")?;
    anyhow::ensure!(bitnames::verify_message(&auth, "hi")? == bitnames::address(&seed(), 3)?);
    anyhow::ensure!(bitnames::sign_message(&keys, 4, "hi").is_err());
    Ok(())
}

const SLIP13_MNEMONIC: &str =
    "alcohol woman abuse must during monitor noble actual mixed trade anger aisle";

/// Vectors from SLIP-13 and the Trezor `sign_identity` test.
#[test]
fn site_key_matches_slip13() -> anyhow::Result<()> {
    let cases = [
        (
            "https://satoshi@bitcoin.org/login",
            0,
            [2147483661, 2637750992, 2845082444, 3761103859, 4005495825],
            "023a472219ad3327b07c18273717bb3a40b39b743756bf287fbd5fa9d263237f45",
        ),
        (
            "ftp://satoshi@bitcoin.org:2323/pub",
            3,
            [2147483661, 3098912377, 2734671409, 3632509519, 3125730426],
            "0266cf12d2ba381c5fd797da0d64f59c07a6f1b034ad276cca6bf2729e92b20d9c",
        ),
    ];
    let seed = keys::seed_from_mnemonic(SLIP13_MNEMONIC, "")?;
    let secp = bitcoin::secp256k1::Secp256k1::new();
    for (uri, index, path, public_key) in cases {
        let got = connect::site_key_path(uri, index);
        let numbers: Vec<u32> = got.into_iter().map(|c| u32::from(*c)).collect();
        anyhow::ensure!(numbers == path, "{uri}: {got}");
        let key = keys::Master::new(&seed)?.derive(&secp, &got)?;
        let public = key.0.private_key.public_key(&secp).to_string();
        anyhow::ensure!(public == public_key, "{uri}: {public}");
    }
    let key = connect::site_identity_key(&seed, "https://satoshi@bitcoin.org/login")?;
    anyhow::ensure!(
        hex_bytes("3a472219ad3327b07c18273717bb3a40b39b743756bf287fbd5fa9d263237f45") == key
    );
    Ok(())
}

#[test]
fn site_key_is_fixed_per_origin() -> anyhow::Result<()> {
    let restored = keys::seed_from_mnemonic(MNEMONIC, "")?;
    let a = connect::site_identity_key(&seed(), "https://sidepot.cash")?;
    anyhow::ensure!(a == connect::site_identity_key(&restored, "https://sidepot.cash")?);
    anyhow::ensure!(a != connect::site_identity_key(&seed(), "https://example.com")?);
    let other = keys::seed_from_mnemonic(MNEMONIC, "passphrase")?;
    anyhow::ensure!(a != connect::site_identity_key(&other, "https://sidepot.cash")?);
    Ok(())
}

#[test]
fn sign_in_verifies_with_the_site_key() -> anyhow::Result<()> {
    use bitcoin::secp256k1::{Message, Secp256k1, XOnlyPublicKey, schnorr::Signature};
    let text = "sidepot.cash wants you to sign in with your BitWindow key:\nabc";
    let sig = connect::sign_in(&seed(), "https://sidepot.cash", text)?;
    let key = XOnlyPublicKey::from_slice(&connect::site_identity_key(
        &seed(),
        "https://sidepot.cash",
    )?)?;
    let secp = Secp256k1::verification_only();
    let sig = Signature::from_slice(&sig)?;
    secp.verify_schnorr(
        &sig,
        &Message::from_digest(connect::sign_in_hash(text)),
        &key,
    )?;
    anyhow::ensure!(
        secp.verify_schnorr(
            &sig,
            &Message::from_digest(connect::sign_in_hash("other")),
            &key
        )
        .is_err()
    );
    let tag = bitcoin::hashes::sha256::Hash::hash(b"BitWindow/connect/sign-in");
    let mut data = tag.to_byte_array().to_vec();
    data.extend_from_slice(tag.as_byte_array());
    data.extend_from_slice(text.as_bytes());
    anyhow::ensure!(
        connect::sign_in_hash(text) == bitcoin::hashes::sha256::Hash::hash(&data).to_byte_array()
    );
    Ok(())
}

fn bip322_vector_key() -> anyhow::Result<bitcoin::PrivateKey> {
    Ok(bitcoin::PrivateKey::from_wif(
        "L3VFeEujGtevx9w18HD1fhRbCH67Az2dpCymeRE1SoPK6XQtaN2k",
    )?)
}

/// `tx_hashes` of the BIP322 basic test vectors.
#[test]
fn bip322_hashes_match_vectors() -> anyhow::Result<()> {
    let address: bitcoin::Address = "bc1q9vza2e8x573nczrlzms0wvx3gsqjx7vavgkx0l"
        .parse::<bitcoin::Address<_>>()?
        .assume_checked();
    let cases = [
        (
            "",
            "c90c269c4f8fcbe6880f72a721ddfbf1914268a794cbb21cfafee13770ae19f1",
            "c5680aa69bb8d860bf82d4e9cd3504b55dde018de765a91bb566283c545a99a7",
            "1e9654e951a5ba44c8604c4de6c67fd78a27e81dcadcfe1edf638ba3aaebaed6",
        ),
        (
            "Hello World",
            "f0eb03b1a75ac6d9847f55c624a99169b5dccba2a31f5b23bea77ba270de0a7a",
            "b79d196740ad5217771c1098fc4a4b51e0535c32236c71f1ea4d61a2d603352b",
            "88737ae86f2077145f93cc4b153ae9a1cb8d56afa511988c149c5c8c9d93bddf",
        ),
    ];
    for (message, message_hash, to_spend, to_sign) in cases {
        anyhow::ensure!(
            connect::bip322_message_hash(message.as_bytes()) == hex_bytes(message_hash)[..]
        );
        let spend = connect::bip322_to_spend(&address.script_pubkey(), message.as_bytes());
        anyhow::ensure!(spend.compute_txid().to_string() == to_spend);
        let sign = connect::bip322_to_sign(&spend, Witness::new());
        anyhow::ensure!(sign.compute_txid().to_string() == to_sign);
    }
    Ok(())
}

/// `simple` P2WPKH cases of the BIP322 basic test vectors: the second signature, with no low-R grinding.
#[test]
fn bip322_simple_matches_vectors() -> anyhow::Result<()> {
    let key = bip322_vector_key()?;
    let cases = [
        (
            "",
            "smpAkgwRQIhAPkJ1Q4oYS0htvyuSFHLxRQpFAY56b70UvE7Dxazen0ZAiAtZfFz1S6T6I23MWI2lK/pcNTWncuyL8UL+oMdydVgzAEhAsfxIAMZZEKUPYWI4BruhAQjzFT8FSFSajuFwrDL1Yhy",
        ),
        (
            "Hello World",
            "smpAkgwRQIhAOzyynlqt93lOKJr+wmmxIens//zPzl9tqIOua93wO6MAiBi5n5EyAcPScOjf1lAqIUIQtr3zKNeavYabHyR8eGhowEhAsfxIAMZZEKUPYWI4BruhAQjzFT8FSFSajuFwrDL1Yhy",
        ),
    ];
    for (message, want) in cases {
        let got = connect::bip322_sign_p2wpkh(&key.inner, message.as_bytes())?;
        anyhow::ensure!(got == want, "{message:?}: {got}");
    }
    Ok(())
}

fn verify_bip322(signed: &str, address: &bitcoin::Address, message: &str) -> anyhow::Result<()> {
    use base64::Engine as _;
    use bitcoin::secp256k1::{PublicKey, Secp256k1, ecdsa::Signature};
    let raw = base64::engine::general_purpose::STANDARD.decode(
        signed
            .strip_prefix("smp")
            .ok_or_else(|| anyhow::anyhow!("no smp prefix"))?,
    )?;
    let witness: Witness = deserialize(&raw)?;
    anyhow::ensure!(witness.len() == 2);
    let public = PublicKey::from_slice(&witness[1])?;
    let compressed = bitcoin::CompressedPublicKey(public);
    anyhow::ensure!(ScriptBuf::new_p2wpkh(&compressed.wpubkey_hash()) == address.script_pubkey());
    let sig_bytes = &witness[0];
    let sig = Signature::from_der(&sig_bytes[..sig_bytes.len() - 1])?;
    let sighash = connect::bip322_p2wpkh_sighash(&public, message.as_bytes())?;
    Secp256k1::verification_only().verify_ecdsa(&sighash, &sig, &public)?;
    Ok(())
}

#[test]
fn bip322_sign_uses_the_wallet_address() -> anyhow::Result<()> {
    let account = account(Network::Signet);
    let signed = connect::bip322_sign(&account, &seed(), false, 3, "prove it")?;
    verify_bip322(&signed, &account.address(false, 3)?, "prove it")?;
    let other_seed = keys::seed_from_mnemonic(MNEMONIC, "passphrase")?;
    anyhow::ensure!(matches!(
        connect::bip322_sign(&account, &other_seed, false, 3, "x"),
        Err(Error::SeedMismatch)
    ));
    Ok(())
}

const PAYMENT: &str = "urn:bitwindow:payment:0";
const OTHER_PAYMENT: &str = "urn:bitwindow:payment:1";
const SLOT: u8 = 9;

fn site_account(wallet: &Account, origin: &str) -> Account {
    connect::site_account_from_seed(wallet, &seed(), origin).unwrap()
}

fn site_address(chain: &str, origin: &str, index: u32, slot: u8) -> [u8; 20] {
    connect::sidechain_addresses(&seed(), origin, index, 1, slot.into(), chain).unwrap()[0]
}

fn site_thunder_address(origin: &str, index: u32) -> thunder_types::Address {
    thunder_types::Address(site_address("thunder", origin, index, SLOT))
}

/// One wallet coin, then one coin at payment address 4 of `PAYMENT`.
fn mixed_coins(wallet: &Account) -> (Transaction, Vec<l1::Utxo>) {
    mixed_coins_of(wallet, PAYMENT)
}

fn mixed_coins_of(wallet: &Account, origin: &str) -> (Transaction, Vec<l1::Utxo>) {
    let site = site_account(wallet, origin);
    let mut funding = funding_tx(wallet, &[30_000, 50_000]);
    funding.output[1].script_pubkey = site.address(false, 4).unwrap().script_pubkey();
    let mut coins = utxos(&funding);
    coins[1].index = 4;
    coins[1].site = Some(l1::Site {
        origin: origin.to_owned(),
        account: site.xpub_with_origin(),
    });
    (funding, coins)
}

fn send_60k(wallet: &Account, coins: &[l1::Utxo]) -> Result<l1::Built, Error> {
    deposit::build_send(
        wallet,
        coins,
        &[],
        &[l1::Recipient {
            address: "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx".to_owned(),
            value_sats: 60_000,
        }],
        2.0,
        5,
        None,
    )
}

#[test]
fn site_account_round_trips() -> anyhow::Result<()> {
    for network in [Network::Signet, Network::Regtest, Network::ECash] {
        let wallet = account(network);
        let site = site_account(&wallet, PAYMENT);
        let xpub = site.xpub_with_origin();
        anyhow::ensure!(
            xpub.starts_with(&format!(
                "[73c5da0a/{}]",
                connect::site_key_path(PAYMENT, 256)
            )),
            "{xpub}"
        );
        let read = connect::site_account(&wallet, PAYMENT, &xpub)?;
        anyhow::ensure!(read.address(false, 7)? == site.address(false, 7)?);
        let secp = bitcoin::secp256k1::Secp256k1::new();
        let path = connect::site_l1_address_path(PAYMENT, 7)?;
        let key = keys::Master::new(&seed())?.derive(&secp, &path)?;
        let public = bitcoin::CompressedPublicKey(key.0.private_key.public_key(&secp));
        anyhow::ensure!(
            site.address(false, 7)? == bitcoin::Address::p2wpkh(&public, network.bitcoin())
        );
    }
    Ok(())
}

#[test]
fn site_account_rejects_another_site_or_wallet() -> anyhow::Result<()> {
    let wallet = account(Network::Signet);
    let xpub = site_account(&wallet, PAYMENT).xpub_with_origin();
    anyhow::ensure!(matches!(
        connect::site_account(&wallet, OTHER_PAYMENT, &xpub),
        Err(Error::SiteAccountPath)
    ));
    anyhow::ensure!(matches!(
        connect::site_account(&wallet, PAYMENT, &wallet.xpub_with_origin()),
        Err(Error::SiteAccountPath)
    ));
    let (_, bare) = xpub.split_once(']').unwrap();
    anyhow::ensure!(matches!(
        connect::site_account(&wallet, PAYMENT, bare),
        Err(Error::SiteAccountPath)
    ));
    anyhow::ensure!(matches!(
        connect::site_account(&wallet, PAYMENT, &xpub.replace("73c5da0a", "00000000")),
        Err(Error::SiteAccountWallet)
    ));
    anyhow::ensure!(matches!(
        connect::site_account(&account(Network::ECash), PAYMENT, &xpub),
        Err(Error::AccountKeyNetwork)
    ));
    let other_seed = keys::seed_from_mnemonic(MNEMONIC, "passphrase")?;
    anyhow::ensure!(matches!(
        connect::site_account_from_seed(&wallet, &other_seed, PAYMENT),
        Err(Error::SeedMismatch)
    ));
    Ok(())
}

#[test]
fn site_addresses_are_separate() -> anyhow::Result<()> {
    let wallet = account(Network::Signet);
    let mut l1_addresses = std::collections::HashSet::new();
    let mut thunder_addresses = std::collections::HashSet::new();
    for index in 0..3 {
        l1_addresses.insert(wallet.address(false, index)?.to_string());
        thunder_addresses.insert(thunder::address(&seed(), index)?.0);
        for origin in [PAYMENT, OTHER_PAYMENT] {
            l1_addresses.insert(
                site_account(&wallet, origin)
                    .address(false, index)?
                    .to_string(),
            );
            thunder_addresses.insert(site_thunder_address(origin, index).0);
        }
    }
    anyhow::ensure!(l1_addresses.len() == 9);
    anyhow::ensure!(thunder_addresses.len() == 9);
    Ok(())
}

/// Changed derivation makes the coins of a site unreachable.
#[test]
fn site_addresses_are_fixed() -> anyhow::Result<()> {
    let site = site_account(&account(Network::ECash), PAYMENT);
    let l1 = site.address(false, 0)?.to_string();
    anyhow::ensure!(l1 == "bc1qgpqg7ve5wvdq8lnec2t84htfczh5hscngw0sxz", "{l1}");
    let thunder = site_thunder_address(PAYMENT, 0).as_base58();
    anyhow::ensure!(thunder == "3tShoaaEr6BcmvjamDW9qkPpktKo", "{thunder}");
    Ok(())
}

#[test]
fn l1_send_spends_wallet_and_site_coins() -> anyhow::Result<()> {
    let wallet = account(Network::Signet);
    let (funding, coins) = mixed_coins(&wallet);
    let built = send_60k(&wallet, &coins)?;
    anyhow::ensure!(built.preview.inputs.len() == 2);
    anyhow::ensure!(built.preview.outputs[1].address == Some(wallet.address(true, 5)?.to_string()));
    let raw = l1::sign(&built.psbt, &seed(), &[serialize(&funding)])?;
    verify_consensus(&raw, &funding)?;
    anyhow::ensure!(
        !raw.windows(PAYMENT.len())
            .any(|window| window == PAYMENT.as_bytes())
    );
    Ok(())
}

#[test]
fn l1_send_rejects_bad_site_coins() -> anyhow::Result<()> {
    let wallet = account(Network::Signet);
    let (_, mut coins) = mixed_coins(&wallet);
    coins[1].change = true;
    anyhow::ensure!(matches!(
        send_60k(&wallet, &coins),
        Err(Error::SiteChange { index: 4 })
    ));
    let (_, mut coins) = mixed_coins(&wallet);
    coins[1].site.as_mut().unwrap().origin = OTHER_PAYMENT.to_owned();
    anyhow::ensure!(matches!(
        send_60k(&wallet, &coins),
        Err(Error::SiteAccountPath)
    ));
    Ok(())
}

#[test]
fn sign_l1_checks_site_paths() -> anyhow::Result<()> {
    use bitcoin::{Psbt, bip32::ChildNumber};
    let wallet = account(Network::Signet);
    let (funding, coins) = mixed_coins(&wallet);
    let built = send_60k(&wallet, &coins)?;
    let prev = [serialize(&funding)];
    let psbt = Psbt::deserialize(&built.psbt)?;
    let site_input = psbt
        .inputs
        .iter()
        .position(|input| !input.proprietary.is_empty())
        .unwrap();
    let wallet_input = 1 - site_input;
    let is_site_path_error = |psbt: &Psbt, want: usize| {
        matches!(
            l1::sign(&psbt.serialize(), &seed(), &prev),
            Err(Error::InputSitePath { input }) if input == want
        )
    };

    let mut no_origin = psbt.clone();
    no_origin.inputs[site_input].proprietary.clear();
    anyhow::ensure!(matches!(
        l1::sign(&no_origin.serialize(), &seed(), &prev),
        Err(Error::InputKeyPath { input }) if input == site_input
    ));

    for origin in [OTHER_PAYMENT.as_bytes(), &[0xff]] {
        let mut wrong_origin = psbt.clone();
        wrong_origin.inputs[site_input]
            .proprietary
            .insert(l1::site_origin_key(), origin.to_vec());
        anyhow::ensure!(is_site_path_error(&wrong_origin, site_input));
    }

    let mut wallet_as_site = psbt.clone();
    wallet_as_site.inputs[wallet_input]
        .proprietary
        .insert(l1::site_origin_key(), PAYMENT.as_bytes().to_vec());
    anyhow::ensure!(is_site_path_error(&wallet_as_site, wallet_input));

    let account_path = connect::site_l1_path(PAYMENT);
    let normal = |index| ChildNumber::Normal { index };
    let hardened = |index| ChildNumber::Hardened { index };
    let bad_paths = [
        connect::site_key_path(PAYMENT, 0).extend([normal(0), normal(4)]),
        connect::site_key_path(PAYMENT, 1).extend([normal(0), normal(4)]),
        connect::site_key_path(PAYMENT, 9).extend([normal(0), normal(4)]),
        account_path.clone(),
        account_path.extend([normal(4)]),
        account_path.extend([normal(1), normal(4)]),
        account_path.extend([hardened(0), normal(4)]),
        account_path.extend([normal(0), hardened(4)]),
        account_path.extend([normal(0), normal(4), normal(0)]),
    ];
    for path in bad_paths {
        let mut bad = psbt.clone();
        for (_, key_path) in bad.inputs[site_input].bip32_derivation.values_mut() {
            *key_path = path.clone();
        }
        anyhow::ensure!(is_site_path_error(&bad, site_input), "{path}");
    }

    let mut wrong_index = psbt.clone();
    for (_, key_path) in wrong_index.inputs[site_input].bip32_derivation.values_mut() {
        *key_path = connect::site_l1_address_path(PAYMENT, 5)?;
    }
    anyhow::ensure!(matches!(
        l1::sign(&wrong_index.serialize(), &seed(), &prev),
        Err(Error::InputKeyMismatch { input }) if input == site_input
    ));
    Ok(())
}

#[test]
fn bip322_sign_uses_the_site_address() -> anyhow::Result<()> {
    let wallet = account(Network::Signet);
    let signed = connect::bip322_sign_site(&wallet, &seed(), PAYMENT, 3, "prove it")?;
    let address = site_account(&wallet, PAYMENT).address(false, 3)?;
    verify_bip322(&signed, &address, "prove it")?;
    anyhow::ensure!(verify_bip322(&signed, &address, "other").is_err());
    anyhow::ensure!(verify_bip322(&signed, &wallet.address(false, 3)?, "prove it").is_err());
    let other_seed = keys::seed_from_mnemonic(MNEMONIC, "passphrase")?;
    anyhow::ensure!(matches!(
        connect::bip322_sign_site(&wallet, &other_seed, PAYMENT, 3, "x"),
        Err(Error::SeedMismatch)
    ));
    Ok(())
}

fn site_thunder_utxo(address_index: u32, vout: u32, value_sats: u64) -> thunder::Utxo {
    thunder::Utxo {
        address: site_thunder_address(PAYMENT, address_index).0.to_vec(),
        site_origin: Some(PAYMENT.to_owned()),
        site_slot: Some(SLOT.into()),
        ..thunder_utxo(address_index, vout, value_sats)
    }
}

#[test]
fn thunder_spends_wallet_and_site_coins() -> anyhow::Result<()> {
    let change = thunder::address(&seed(), 2)?;
    let recipient = thunder::Recipient {
        address: vec![9; 20],
        value_sats: 10_000,
    };
    let coins = [thunder_utxo(0, 0, 6_000), site_thunder_utxo(4, 1, 5_000)];
    let tx = thunder::transfer(
        &seed(),
        &coins,
        std::slice::from_ref(&recipient),
        300,
        &change.0,
    )?;
    verify_thunder(&tx)?;
    anyhow::ensure!(tx.transaction.inputs.0.len() == 2);
    let tx = thunder::withdrawal(
        &seed(),
        Network::Signet,
        &coins,
        &thunder::Withdrawal {
            mainchain_address: "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx".to_owned(),
            amount_sats: 9_000,
            fee_sats: 300,
            mainchain_fee_sats: 500,
            change_address: change.0.to_vec(),
        },
    )?;
    verify_thunder(&tx)?;

    for origin in [None, Some(OTHER_PAYMENT.to_owned())] {
        let mut wrong = site_thunder_utxo(4, 1, 50_000);
        wrong.site_origin = origin;
        anyhow::ensure!(matches!(
            thunder::transfer(
                &seed(),
                &[wrong],
                std::slice::from_ref(&recipient),
                300,
                &change.0
            ),
            Err(Error::ThunderAddressMismatch { input: 0 })
        ));
    }
    Ok(())
}

#[test]
fn site_thunder_root_uses_the_sidechain_slot() -> anyhow::Result<()> {
    let secp = bitcoin::secp256k1::Secp256k1::new();
    let master = bitcoin::bip32::Xpriv::new_master(bitcoin::NetworkKind::Main, seed().as_slice())?;
    for origin in [PAYMENT, OTHER_PAYMENT] {
        let mut roots = std::collections::HashSet::new();
        for slot in [0, 1, 9, 255] {
            let key = master.derive_priv(&secp, &connect::site_key_path(origin, slot))?;
            let root =
                connect::site_sidechain_root(&seed(), origin, connect::sidechain_slot(slot)?)?;
            anyhow::ensure!(*root == key.private_key.secret_bytes());
            roots.insert(*root);
        }
        anyhow::ensure!(roots.len() == 4);
    }
    for slot in [256, 265, u32::MAX] {
        anyhow::ensure!(matches!(
            connect::sidechain_slot(slot),
            Err(Error::SidechainSlot(got)) if got == slot
        ));
    }
    Ok(())
}

fn slot_utxo(origin: &str, slot: u8, site_slot: Option<u32>) -> thunder::Utxo {
    thunder::Utxo {
        address: site_address("thunder", origin, 4, slot).to_vec(),
        site_origin: Some(origin.to_owned()),
        site_slot,
        ..thunder_utxo(4, slot.into(), 5_000)
    }
}

fn spend_thunder(coins: &[thunder::Utxo]) -> Result<thunder_types::AuthorizedTransaction, Error> {
    let recipient = thunder::Recipient {
        address: vec![9; 20],
        value_sats: 1_000,
    };
    thunder::transfer(&seed(), coins, &[recipient], 300, &[8; 20])
}

#[test]
fn thunder_spends_site_coins_of_each_slot() -> anyhow::Result<()> {
    for origin in [PAYMENT, OTHER_PAYMENT] {
        let coins = [0, 1, 9, 255].map(|slot| slot_utxo(origin, slot, Some(slot.into())));
        verify_thunder(&spend_thunder(&coins)?)?;
        for (slot, wrong) in [(0, 1), (9, 0), (255, 9)] {
            anyhow::ensure!(matches!(
                spend_thunder(&[slot_utxo(origin, slot, Some(wrong))]),
                Err(Error::ThunderAddressMismatch { input: 0 })
            ));
        }
        for slot in [256, 265, u32::MAX] {
            anyhow::ensure!(matches!(
                spend_thunder(&[slot_utxo(origin, 9, Some(slot))]),
                Err(Error::SidechainSlot(got)) if got == slot
            ));
        }
    }
    Ok(())
}

#[test]
fn thunder_rejects_a_site_coin_with_no_slot() -> anyhow::Result<()> {
    let coins = [slot_utxo(PAYMENT, 9, Some(9)), slot_utxo(PAYMENT, 9, None)];
    anyhow::ensure!(matches!(
        spend_thunder(&coins),
        Err(Error::SiteSlotMissing { input: 1 })
    ));
    Ok(())
}

#[test]
fn payment_accounts_use_the_l1_index() -> anyhow::Result<()> {
    for origin in [PAYMENT, OTHER_PAYMENT, "urn:bitwindow:payment:255"] {
        anyhow::ensure!(connect::site_l1_path(origin) == connect::site_key_path(origin, 256));
        let wallet = account(Network::Signet);
        let (funding, coins) = mixed_coins_of(&wallet, origin);
        let built = send_60k(&wallet, &coins)?;
        let prev = [serialize(&funding)];
        verify_consensus(&l1::sign(&built.psbt, &seed(), &prev)?, &funding)?;

        let mut wrong = coins;
        let site = wrong[1].site.as_mut().unwrap();
        site.account = site.account.replace(
            &connect::site_key_path(origin, 256).to_string(),
            &connect::site_key_path(origin, 1).to_string(),
        );
        anyhow::ensure!(matches!(
            send_60k(&wallet, &wrong),
            Err(Error::SiteAccountPath)
        ));

        let signed = connect::bip322_sign_site(&wallet, &seed(), origin, 3, "prove it")?;
        let address = site_account(&wallet, origin).address(false, 3)?;
        verify_bip322(&signed, &address, "prove it")?;
    }
    Ok(())
}

#[test]
fn site_batch_matches_each_address() -> anyhow::Result<()> {
    let root = connect::site_sidechain_root(&seed(), PAYMENT, SLOT)?;
    let root = root.as_slice();
    let addresses = |chain, start, count, slot| {
        connect::sidechain_addresses(&seed(), PAYMENT, start, count, slot, chain)
    };
    let mut all = std::collections::HashSet::new();
    for chain in ["thunder", "bitnames", "truthcoin"] {
        let batch = addresses(chain, 0, 100, 9)?;
        anyhow::ensure!(batch.len() == 100);
        for (got, index) in batch.iter().zip(0..) {
            let want = match chain {
                "thunder" => {
                    let key = thunder_types::bip32::derive_signing_key(root, index + 1)?;
                    thunder_types::authorization::get_address((&key).into()).0
                }
                "bitnames" => {
                    let key = plain_bitnames_types::bip32::derive_signing_key(root, index)?;
                    plain_bitnames_types::authorization::get_address((&key).into()).0
                }
                _ => {
                    let key = truthcoin_dc_types::bip32::derive_signing_key(root, index)?;
                    truthcoin_dc_types::authorization::get_address(&(&key).into()).0
                }
            };
            anyhow::ensure!(*got == want, "{chain} {index}");
        }
        all.extend(batch.iter().copied());
        anyhow::ensure!(addresses(chain, 40, 5, 9)? == batch[40..45]);
        anyhow::ensure!(addresses(chain, 7, 0, 9)?.is_empty());
        anyhow::ensure!(matches!(
            addresses(chain, u32::MAX, 1, 9),
            Err(Error::AddressRange)
        ));
        for slot in [0, 1, 255] {
            all.extend(addresses(chain, 0, 1, slot)?);
        }
        for slot in [256, 265, u32::MAX] {
            anyhow::ensure!(matches!(
                addresses(chain, 0, 1, slot),
                Err(Error::SidechainSlot(got)) if got == slot
            ));
        }
    }
    anyhow::ensure!(all.len() == 3 * 103);
    anyhow::ensure!(matches!(
        addresses("coinshift", 0, 1, 9),
        Err(Error::SiteChain(_))
    ));
    Ok(())
}

/// Changed derivation makes the coins of a payment account unreachable.
#[test]
fn payment_sidechain_addresses_are_fixed() -> anyhow::Result<()> {
    let bitnames = plain_bitnames_types::Address(site_address("bitnames", PAYMENT, 0, 2));
    let truthcoin = truthcoin_dc_types::Address(site_address("truthcoin", PAYMENT, 0, 13));
    let got = [bitnames.as_base58(), truthcoin.as_base58()];
    anyhow::ensure!(
        got == [
            "3aJhpMvPyZcnN5eRp8dF9PdMBq6n",
            "3m9AhcnddHd4krtUhZPisvwt9tHF"
        ],
        "{got:?}"
    );
    Ok(())
}

fn site_bitnames_utxo(slot: u8, site_slot: Option<u32>) -> bitnames::Utxo {
    bitnames::Utxo {
        address: site_address("bitnames", PAYMENT, 4, slot).to_vec(),
        site_origin: Some(PAYMENT.to_owned()),
        site_slot,
        ..bitnames_utxo(4, slot.into(), 5_000)
    }
}

#[test]
fn bitnames_spends_wallet_and_site_coins() -> anyhow::Result<()> {
    let to = [bitnames::Recipient {
        address: vec![9; 20],
        value_sats: 7_000,
        memo: None,
    }];
    let transfer =
        |coins: &[bitnames::Utxo]| bitnames::transfer(&seed(), coins, &to, 100, &[8; 20]);
    for slot in [0, 2, 255] {
        let coins = [
            bitnames_utxo(0, 500, 6_000),
            site_bitnames_utxo(slot, Some(slot.into())),
        ];
        let tx = verify_bitnames(&transfer(&coins)?)?;
        anyhow::ensure!(tx.transaction.inputs.len() == 2);
        anyhow::ensure!(bitnames_value(&tx.transaction.outputs.as_slice()[1]) == Some(3_900));
        let tx = bitnames::withdrawal(
            &seed(),
            Network::Signet,
            &coins,
            &bitnames::Withdrawal {
                mainchain_address: "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx".to_owned(),
                amount_sats: 8_000,
                fee_sats: 100,
                mainchain_fee_sats: 500,
                change_address: vec![8; 20],
            },
        )?;
        verify_bitnames(&tx)?;
    }

    let with = |site| [bitnames_utxo(0, 500, 6_000), site];
    anyhow::ensure!(matches!(
        transfer(&with(site_bitnames_utxo(2, Some(3)))),
        Err(Error::BitNamesAddressMismatch { input: 1 })
    ));
    anyhow::ensure!(matches!(
        transfer(&with(site_bitnames_utxo(2, Some(258)))),
        Err(Error::SidechainSlot(258))
    ));
    anyhow::ensure!(matches!(
        transfer(&with(site_bitnames_utxo(2, None))),
        Err(Error::SiteSlotMissing { input: 1 })
    ));
    let mut no_site = site_bitnames_utxo(2, Some(2));
    no_site.site_origin = None;
    anyhow::ensure!(matches!(
        transfer(&with(no_site)),
        Err(Error::BitNamesAddressMismatch { input: 1 })
    ));

    let keys = bitnames::SigningKeys(
        bitnames::signing_keys(&seed(), &[0, 4])?
            .into_iter()
            .map(|(key_index, key)| bitnames::IndexedKey { key_index, key })
            .collect(),
    );
    anyhow::ensure!(matches!(
        bitnames::transfer(
            &keys,
            &with(site_bitnames_utxo(2, Some(2))),
            &to,
            100,
            &[8; 20]
        ),
        Err(Error::BitNamesSiteKey { input: 1 })
    ));
    Ok(())
}

fn site_truthcoin_utxo(slot: u8, site_slot: Option<u32>) -> truthcoin::Utxo {
    truthcoin::Utxo {
        address: site_address("truthcoin", PAYMENT, 4, slot).to_vec(),
        site_origin: Some(PAYMENT.to_owned()),
        site_slot,
        ..truthcoin_utxo(4, slot.into(), 5_000)
    }
}

fn spend_truthcoin(
    coins: &[truthcoin::Utxo],
    value_sats: u64,
    fee_rate: u64,
) -> Result<truthcoin_dc_types::AuthorizedTransaction, Error> {
    let recipient = truthcoin::Recipient {
        address: vec![9; 20],
        value_sats,
    };
    truthcoin::transfer(&seed(), coins, &[recipient], fee_rate, &[8; 20])
}

#[test]
fn truthcoin_spends_wallet_and_site_coins() -> anyhow::Result<()> {
    for slot in [0, 13, 255] {
        let coins = [
            truthcoin_utxo(0, 500, 6_000),
            site_truthcoin_utxo(slot, Some(slot.into())),
        ];
        let tx = spend_truthcoin(&coins, 8_000, 1)?;
        verify_truthcoin(&tx)?;
        anyhow::ensure!(tx.transaction.inputs.len() == 2);
        let tx = truthcoin::withdrawal(
            &seed(),
            Network::Signet,
            &coins,
            &truthcoin::Withdrawal {
                mainchain_address: "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx".to_owned(),
                amount_sats: 8_000,
                mainchain_fee_sats: 500,
                fee_rate: 1,
                change_address: vec![8; 20],
            },
        )?;
        verify_truthcoin(&tx)?;
    }
    let with = |site| [truthcoin_utxo(0, 500, 6_000), site];
    anyhow::ensure!(matches!(
        spend_truthcoin(&with(site_truthcoin_utxo(13, Some(9))), 8_000, 1),
        Err(Error::TruthcoinAddressMismatch { input: 1 })
    ));
    anyhow::ensure!(matches!(
        spend_truthcoin(&with(site_truthcoin_utxo(13, Some(269))), 8_000, 1),
        Err(Error::SidechainSlot(269))
    ));
    anyhow::ensure!(matches!(
        spend_truthcoin(&with(site_truthcoin_utxo(13, None)), 8_000, 1),
        Err(Error::SiteSlotMissing { input: 1 })
    ));
    let mut no_site = site_truthcoin_utxo(13, Some(13));
    no_site.site_origin = None;
    anyhow::ensure!(matches!(
        spend_truthcoin(&with(no_site), 8_000, 1),
        Err(Error::TruthcoinAddressMismatch { input: 1 })
    ));
    Ok(())
}

#[test]
fn truthcoin_transfer_fee_matches_the_signed_transfer() -> anyhow::Result<()> {
    let mut deposit = truthcoin_utxo(1, 501, 6_000);
    deposit.outpoint = truthcoin::TruthcoinOutPoint::Deposit(truthcoin::OutPointRef {
        txid: vec![2; 32],
        vout: 3,
    });
    let coins = [
        truthcoin_utxo(0, 500, 6_000),
        site_truthcoin_utxo(13, Some(13)),
        deposit,
    ];
    let fee = |value_sats, fee_rate| {
        let recipient = truthcoin::Recipient {
            address: vec![9; 20],
            value_sats,
        };
        truthcoin::transfer_fee(&coins, recipient, fee_rate, &[8; 20])
    };
    // 5_700 leaves no change. The others spend one, two and three coins.
    for (value_sats, fee_rate, inputs) in [
        (1_000, 1, 1),
        (1_000, 3, 1),
        (5_700, 1, 1),
        (8_000, 1, 2),
        (12_000, 2, 3),
    ] {
        let tx = spend_truthcoin(&coins, value_sats, fee_rate)?;
        let count = tx.transaction.inputs.len();
        anyhow::ensure!(count == inputs, "{value_sats}: {count} inputs");
        let spent = coins[..count].iter().map(|coin| coin.value_sats).sum();
        anyhow::ensure!(fee(value_sats, fee_rate)? == truthcoin_fee(&tx, spent));
    }
    anyhow::ensure!(matches!(
        fee(17_000, 1),
        Err(Error::InsufficientFunds {
            available_sats: 17_000,
            ..
        })
    ));
    anyhow::ensure!(matches!(
        fee(1_000, 0),
        Err(Error::FeeRateBelowMinimum { .. })
    ));
    Ok(())
}

#[test]
fn truthcoin_buy_fees_accept_site_coins() -> anyhow::Result<()> {
    let trade = buy_trade(&truthcoin::address(&seed(), 1)?, 1_000);
    let coins = [site_truthcoin_utxo(13, Some(13))];
    let fees = truthcoin::buy_fees(&coins, &trade, 1)?;
    let change = truthcoin::address(&seed(), 2)?;
    let truthcoin::Buy::Split { split, trade } =
        truthcoin::buy(&seed(), &coins, &trade, 1, 1, &change.0)?
    else {
        anyhow::bail!("expected a split");
    };
    verify_truthcoin(&split)?;
    verify_truthcoin(&trade)?;
    anyhow::ensure!(fees.split_fee_sats == truthcoin_fee(&split, 5_000));
    Ok(())
}
