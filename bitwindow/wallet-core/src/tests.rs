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
    Error,
    deposit::{self, Ctip, MAX_DESTINATION_LEN, Treasury, TreasuryOpcode},
    keys::{self, Account},
    l1, message,
    network::Network,
    proto::{WalletKind, WalletSeed, WalletView},
    thunder,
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
    let built = l1::build_send(
        &account,
        &utxos(&funding),
        &[l1::Recipient {
            address: recipient.to_owned(),
            value_sats: 60_000,
        }],
        2.0,
        5,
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
        l1::build_send(
            &account,
            &utxos(&funding),
            &[l1::Recipient {
                address: address.to_owned(),
                value_sats,
            }],
            1.0,
            0,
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
fn sign_l1_checks_prev_txs() -> anyhow::Result<()> {
    let account = account(Network::Signet);
    let funding = funding_tx(&account, &[30_000]);
    let mut lying = utxos(&funding);
    lying[0].value_sats = 3_000_000;
    let recipient = l1::Recipient {
        address: "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx".to_owned(),
        value_sats: 10_000,
    };
    let built = l1::build_send(&account, &lying, std::slice::from_ref(&recipient), 1.0, 0)?;
    anyhow::ensure!(matches!(
        l1::sign(&built.psbt, &seed(), &[serialize(&funding)]),
        Err(Error::PrevoutMismatch { input: 0 })
    ));

    let built = l1::build_send(&account, &utxos(&funding), &[recipient], 1.0, 0)?;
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
        let built = deposit::build(
            &account,
            &utxos(&funding),
            Treasury::from_ctip(9, &ctip(&script))?,
            "s9_2oc4iJyBmMLn9max1ceg3Qdjdm1g_322ddf",
            40_000,
            1.0,
            2,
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
        let send = l1::build_send(
            &account,
            &utxos(&funding),
            &[l1::Recipient {
                address: recipient.to_owned(),
                value_sats: 60_000,
            }],
            2.0,
            5,
        )?;
        let deposit = deposit::build(
            &account,
            &utxos(&funding),
            SLOT_9_NOP5,
            "2oc4iJyBmMLn9max1ceg3Qdjdm1g",
            40_000,
            1.0,
            2,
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
