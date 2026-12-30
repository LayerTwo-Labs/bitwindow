#![cfg(target_arch = "wasm32")]

use bitcoin::{
    Amount, OutPoint, ScriptBuf, Sequence, Transaction, TxIn, TxOut, Witness, absolute::LockTime,
    consensus::serialize, hashes::Hash as _, transaction::Version,
};
use bitwindow_wallet_core::{
    bitnames_addresses, bitnames_claim, bitnames_update, build_deposit, build_l1_send,
    l1_addresses, mnemonic_generate, mnemonic_validate, parse_thunder_address, proto::WalletSeed,
    sign_l1, sign_message, thunder_deposit_address, thunder_transfer, truthcoin_addresses,
    truthcoin_trade_quote, truthcoin_transfer, wallet_view_from_seed,
};
use js_sys::{Array, BigInt, Object, Reflect, Uint8Array};
use prost::Message as _;
use wasm_bindgen::{JsCast as _, JsValue};
use wasm_bindgen_test::wasm_bindgen_test;

const MNEMONIC: &str =
    "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about";

fn object(fields: &[(&str, JsValue)]) -> JsValue {
    let object = Object::new();
    for (key, value) in fields {
        Reflect::set(&object, &JsValue::from_str(key), value).unwrap();
    }
    object.into()
}

fn get(value: &JsValue, key: &str) -> JsValue {
    Reflect::get(value, &JsValue::from_str(key)).unwrap()
}

fn bytes(value: &[u8]) -> JsValue {
    Uint8Array::from(value).into()
}

fn sats(value: u64) -> JsValue {
    BigInt::from(value).into()
}

fn seed() -> Vec<u8> {
    WalletSeed {
        mnemonic: MNEMONIC.to_owned(),
        passphrase: String::new(),
    }
    .encode_to_vec()
}

#[wasm_bindgen_test]
fn mnemonic_round_trip() {
    let mnemonic = mnemonic_generate(24).unwrap();
    mnemonic_validate(&mnemonic).unwrap();
    assert!(mnemonic_generate(11).is_err());
}

#[wasm_bindgen_test]
fn l1_send_and_deposit_sign() {
    let view = wallet_view_from_seed(MNEMONIC, "", "signet").unwrap();
    let addresses: Array = l1_addresses(&view, false, 0, 2).unwrap().unchecked_into();
    assert_eq!(addresses.length(), 2);
    let first = addresses.get(0);
    assert_eq!(get(&first, "index").as_f64(), Some(0.0));
    let script = Uint8Array::new(&get(&first, "scriptPubkey")).to_vec();

    let funding = Transaction {
        version: Version::TWO,
        lock_time: LockTime::ZERO,
        input: vec![TxIn {
            previous_output: OutPoint::new(bitcoin::Txid::from_byte_array([7; 32]), 0),
            script_sig: ScriptBuf::new(),
            sequence: Sequence::MAX,
            witness: Witness::new(),
        }],
        output: vec![TxOut {
            value: Amount::from_sat(100_000),
            script_pubkey: ScriptBuf::from_bytes(script),
        }],
    };
    let utxos = || -> JsValue {
        Array::of1(&object(&[
            ("txid", bytes(funding.compute_txid().as_byte_array())),
            ("vout", JsValue::from(0)),
            ("valueSats", sats(100_000)),
            ("change", JsValue::FALSE),
            ("index", JsValue::from(0)),
        ]))
        .into()
    };
    let prev_txs: JsValue = Array::of1(&bytes(&serialize(&funding))).into();

    let recipients: JsValue = Array::of1(&object(&[
        (
            "address",
            JsValue::from_str("tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx"),
        ),
        ("valueSats", JsValue::from(25_000)),
    ]))
    .into();
    let built = build_l1_send(&view, utxos(), recipients, 1.5, 0, None).unwrap();
    let preview = get(&built, "preview");
    let fee = get(&preview, "feeSats");
    assert!(fee.is_bigint());
    let psbt = Uint8Array::new(&get(&built, "psbt")).to_vec();
    let raw = sign_l1(&psbt, &seed(), prev_txs.clone()).unwrap();
    assert!(!raw.is_empty());

    let ctip_tx = Transaction {
        version: Version::TWO,
        lock_time: LockTime::ZERO,
        input: vec![TxIn {
            previous_output: OutPoint::new(bitcoin::Txid::from_byte_array([3; 32]), 0),
            script_sig: ScriptBuf::new(),
            sequence: Sequence::MAX,
            witness: Witness::new(),
        }],
        output: vec![TxOut {
            value: Amount::from_sat(500_000),
            script_pubkey: ScriptBuf::from_bytes(vec![0xb4, 0x01, 9, 0x51]),
        }],
    };
    let ctip: JsValue = object(&[
        ("txid", bytes(ctip_tx.compute_txid().as_byte_array())),
        ("vout", JsValue::from(0)),
        ("raw", bytes(&serialize(&ctip_tx))),
    ]);
    let built = build_deposit(
        &view,
        utxos(),
        9,
        ctip,
        "2oc4iJyBmMLn9max1ceg3Qdjdm1g",
        40_000,
        1.0,
        0,
    )
    .unwrap();
    let outputs: Array = get(&get(&built, "preview"), "outputs").unchecked_into();
    let treasury = Uint8Array::new(&get(&outputs.get(0), "scriptPubkey")).to_vec();
    assert_eq!(treasury, [0xb4, 0x01, 9, 0x51]);
    assert!(get(&outputs.get(1), "address").is_undefined());
    let psbt = Uint8Array::new(&get(&built, "psbt")).to_vec();
    sign_l1(&psbt, &seed(), prev_txs).unwrap();

    assert!(sign_l1(&psbt, &seed(), Array::new().into()).is_err());
    sign_message(&view, &seed(), false, 0, "hello").unwrap();
}

#[wasm_bindgen_test]
fn thunder_transfer_signs() {
    let address = parse_thunder_address("3HUkLrWpbvLCHwCtUmVhewwRxzBv").unwrap();
    assert_eq!(
        parse_thunder_address(&thunder_deposit_address(&address).unwrap()).unwrap(),
        address
    );
    let utxos: JsValue = Array::of1(&object(&[
        (
            "outpoint",
            object(&[(
                "regular",
                object(&[("txid", bytes(&[1; 32])), ("vout", JsValue::from(0))]),
            )]),
        ),
        ("address", bytes(&address)),
        ("valueSats", sats(6_000)),
        ("addressIndex", JsValue::from(0)),
    ]))
    .into();
    let recipients: JsValue = Array::of1(&object(&[
        ("address", bytes(&[9; 20])),
        ("valueSats", sats(5_000)),
    ]))
    .into();
    let tx = thunder_transfer(&seed(), utxos, recipients, 100, &address).unwrap();
    let json: serde_json::Value = serde_json::from_slice(&tx).unwrap();
    assert_eq!(json["transaction"]["outputs"].as_array().unwrap().len(), 2);
}

#[wasm_bindgen_test]
fn truthcoin_transfer_signs() {
    let addresses: Array = truthcoin_addresses(&seed(), 1, 2).unwrap().unchecked_into();
    assert_eq!(addresses.length(), 2);
    let address = Uint8Array::new(&addresses.get(0)).to_vec();
    let utxos: JsValue = Array::of1(&object(&[
        (
            "outpoint",
            object(&[(
                "payout",
                object(&[("hash", bytes(&[1; 32])), ("vout", JsValue::from(0))]),
            )]),
        ),
        ("address", bytes(&address)),
        ("valueSats", sats(6_000)),
        ("keyIndex", JsValue::from(1)),
    ]))
    .into();
    let recipients: JsValue = Array::of1(&object(&[
        ("address", bytes(&[9; 20])),
        ("valueSats", sats(5_000)),
    ]))
    .into();
    let tx = truthcoin_transfer(&seed(), utxos, recipients, 1, &address).unwrap();
    let json: serde_json::Value = serde_json::from_slice(&tx).unwrap();
    assert_eq!(json["transaction"]["outputs"].as_array().unwrap().len(), 2);

    let legs: JsValue = Array::of1(&object(&[
        ("outcomeIndex", JsValue::from(0)),
        ("shares", BigInt::from(10).into()),
    ]))
    .into();
    let quote = truthcoin_trade_quote(vec![0, 0], 7.0, 0.005, legs).unwrap();
    assert!(get(&quote, "netCostSats").is_bigint());
}

#[wasm_bindgen_test]
fn bitnames_claim_and_update_sign() {
    let addresses: Array = bitnames_addresses(&seed(), 0, 2).unwrap().unchecked_into();
    let address = Uint8Array::new(&addresses.get(0)).to_vec();
    let utxo = |vout: u32| {
        object(&[
            (
                "outpoint",
                object(&[(
                    "regular",
                    object(&[("txid", bytes(&[1; 32])), ("vout", JsValue::from(vout))]),
                )]),
            ),
            ("address", bytes(&address)),
            ("valueSats", sats(6_000)),
            ("keyIndex", JsValue::from(0)),
        ])
    };
    let claim = object(&[
        ("name", JsValue::from_str("dave")),
        ("keyIndex", JsValue::from(0)),
        ("feeSats", sats(1_000)),
    ]);
    let claimed = bitnames_claim(&seed(), Array::of1(&utxo(0)).into(), claim).unwrap();
    let txid = Uint8Array::new(&get(&claimed, "reservationTxid")).to_vec();
    let registration = Uint8Array::new(&get(&claimed, "registration")).to_vec();
    let json: serde_json::Value = serde_json::from_slice(&registration).unwrap();
    let hex: String = txid.iter().map(|b| format!("{b:02x}")).collect();
    assert_eq!(
        json["transaction"]["inputs"][0]["Regular"]["txid"],
        hex.as_str()
    );

    let name_utxo = object(&[
        (
            "outpoint",
            object(&[(
                "regular",
                object(&[("txid", bytes(&[2; 32])), ("vout", JsValue::from(1))]),
            )]),
        ),
        ("address", bytes(&address)),
        ("keyIndex", JsValue::from(0)),
    ]);
    let data = object(&[
        ("paymailFeeSats", object(&[("set", sats(1_500))])),
        ("commitment", JsValue::from_str("delete")),
    ]);
    let tx = bitnames_update(
        &seed(),
        name_utxo,
        Array::of1(&utxo(3)).into(),
        data,
        310,
        &address,
    )
    .unwrap();
    let json: serde_json::Value = serde_json::from_slice(&tx).unwrap();
    let updates = &json["transaction"]["data"]["BitNameUpdate"];
    assert_eq!(updates["paymail_fee_sats"]["Set"], 1_500);
    assert_eq!(updates["socket_addr_v4"], "Retain");
}
