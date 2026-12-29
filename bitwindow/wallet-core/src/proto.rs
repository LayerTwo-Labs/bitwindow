//! Messages of `bitwindow/server/proto/web/v1/wallet_data.proto`.

use zeroize::Zeroize;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord, prost::Enumeration)]
#[repr(i32)]
pub enum WalletKind {
    Unspecified = 0,
    Keys = 1,
    WatchOnly = 2,
}

#[derive(Clone, PartialEq, prost::Message)]
pub struct WalletView {
    #[prost(string, tag = "1")]
    pub name: String,
    #[prost(enumeration = "WalletKind", tag = "2")]
    pub kind: i32,
    #[prost(string, tag = "3")]
    pub network: String,
    #[prost(string, tag = "4")]
    pub l1_account_xpub: String,
    #[prost(bytes = "vec", repeated, tag = "5")]
    pub thunder_addresses: Vec<Vec<u8>>,
    #[prost(message, optional, tag = "6")]
    pub created_at: Option<prost_types::Timestamp>,
    #[prost(bytes = "vec", repeated, tag = "9")]
    pub coinshift_addresses: Vec<Vec<u8>>,
}

#[derive(Clone, PartialEq, prost::Message)]
pub struct WalletSeed {
    #[prost(string, tag = "1")]
    pub mnemonic: String,
    #[prost(string, tag = "2")]
    pub passphrase: String,
}

impl Drop for WalletSeed {
    fn drop(&mut self) {
        self.mnemonic.zeroize();
        self.passphrase.zeroize();
    }
}
