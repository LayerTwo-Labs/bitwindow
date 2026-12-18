export type BitcoinInputType =
  | 'dropdown'
  | 'boolean'
  | 'file'
  | 'directory'
  | 'bitcoinAmount'
  | 'number'
  | 'text'
  | 'command'
  | 'ipAddress'
  | 'network';

export type BitcoinConfOption = {
  key: string;
  category: string;
  description: string;
  tooltip: string;
  inputType: BitcoinInputType;
  isUseful?: boolean;
  defaultValue?: string;
  values?: string[];
  unit?: string;
  min?: number;
  max?: number;
};

export type EnforcerInputType = 'boolean' | 'text' | 'url' | 'number' | 'path' | 'select';

export type EnforcerConfOption = {
  key: string;
  category: string;
  description: string;
  tooltip: string;
  inputType: EnforcerInputType;
  isUseful?: boolean;
  isReadOnly?: boolean;
  defaultValue?: string;
  values?: string[];
};

/** The Bitcoin Core options the configurator offers. */
export const bitcoinConfOptions: BitcoinConfOption[] = [
  { key: 'datadir', category: 'General', description: 'Data Directory', tooltip: 'Specify data directory', inputType: 'directory', isUseful: true },
  { key: 'conf', category: 'General', description: 'Configuration File', tooltip: 'Specify path to read-only configuration file. Relative paths will be prefixed by datadir location (default: bitcoin.conf)', inputType: 'file' },
  { key: 'daemon', category: 'General', description: 'Run as Daemon', tooltip: 'Run in the background as a daemon and accept commands (default: 0)', inputType: 'boolean' },
  { key: 'txindex', category: 'General', description: 'Transaction Index', tooltip: 'Maintain a full transaction index, used by the getrawtransaction rpc call (default: 0)', inputType: 'boolean', isUseful: true },
  { key: 'prune', category: 'General', description: 'Prune Mode', tooltip: 'Reduce storage requirements by enabling pruning (deleting) of old blocks. This allows the pruneblockchain RPC to be called to delete specific blocks and enables automatic pruning of old blocks if a target size in MiB is provided. (default: 0 = disable pruning blocks, 1 = allow manual pruning via RPC, >=550 = automatically prune block files)', inputType: 'number', defaultValue: '0', unit: 'MiB', min: 0 },
  { key: 'dbcache', category: 'General', description: 'Database Cache Size', tooltip: 'Maximum database cache size <n> MiB (minimum 4, default: 450). Make sure you have enough RAM. In addition, unused memory allocated to the mempool is shared with this cache (see -maxmempool).', inputType: 'number', defaultValue: '450', unit: 'MiB', min: 4 },
  { key: 'assumevalid', category: 'General', description: 'Assume Valid Block', tooltip: 'If this block is in the chain assume that it and its ancestors are valid and potentially skip their script verification (0 to verify all)', inputType: 'text' },
  { key: 'blocksdir', category: 'General', description: 'Blocks Directory', tooltip: 'Specify directory to hold blocks subdirectory for *.dat files (default: <datadir>)', inputType: 'directory' },
  { key: 'maxmempool', category: 'General', description: 'Max Mempool Size', tooltip: 'Keep the transaction memory pool below <n> megabytes (default: 300)', inputType: 'number', defaultValue: '300', unit: 'MB', min: 1 },
  { key: 'par', category: 'General', description: 'Script Verification Threads', tooltip: 'Set the number of script verification threads (0 = auto, up to 15, <0 = leave that many cores free, default: 0)', inputType: 'number', defaultValue: '0', min: -15, max: 15 },
  { key: 'pid', category: 'General', description: 'PID File', tooltip: 'Specify pid file. Relative paths will be prefixed by a net-specific datadir location. (default: bitcoind.pid)', inputType: 'file', defaultValue: 'bitcoind.pid' },
  { key: 'addnode', category: 'Connection', description: 'Add Node', tooltip: 'Add a node to connect to and attempt to keep the connection open. This option can be specified multiple times to add multiple nodes; connections are limited to 8 at a time and are counted separately from the -maxconnections limit.', inputType: 'ipAddress' },
  { key: 'maxconnections', category: 'Connection', description: 'Max Connections', tooltip: 'Maintain at most <n> automatic connections to peers (default: 125). This limit does not apply to connections manually added via -addnode or the addnode RPC, which have a separate limit of 8.', inputType: 'number', defaultValue: '125', min: 0 },
  { key: 'port', category: 'Connection', description: 'Listen Port', tooltip: 'Listen for connections on <port> (default: 8333, testnet3: 18333, testnet4: 48333, signet: 38333, regtest: 18444). Not relevant for I2P. If set to a value x, the default onion listening port will be set to x+1.', inputType: 'number', isUseful: true, defaultValue: '8333', min: 1, max: 65535 },
  { key: 'listen', category: 'Connection', description: 'Accept Connections', tooltip: 'Accept connections from outside (default: 1 if no -proxy, -connect or -maxconnections=0)', inputType: 'boolean', isUseful: true },
  { key: 'connect', category: 'Connection', description: 'Connect Only To', tooltip: 'Connect only to the specified node; -noconnect disables automatic connections. This option can be specified multiple times to connect to multiple nodes.', inputType: 'ipAddress' },
  { key: 'bind', category: 'Connection', description: 'Bind Address', tooltip: 'Bind to given address and always listen on it (default: 0.0.0.0). Use [host]:port notation for IPv6. Append =onion to tag any incoming connections.', inputType: 'network' },
  { key: 'proxy', category: 'Connection', description: 'SOCKS5 Proxy', tooltip: 'Connect through SOCKS5 proxy, set -noproxy to disable (default: disabled). May be a local file path prefixed with "unix:" if the proxy supports it.', inputType: 'network' },
  { key: 'discover', category: 'Connection', description: 'Discover Own IP', tooltip: 'Discover own IP addresses (default: 1 when listening and no -externalip or -proxy)', inputType: 'boolean' },
  { key: 'dns', category: 'Connection', description: 'Allow DNS Lookups', tooltip: 'Allow DNS lookups for -addnode, -seednode and -connect (default: 1)', inputType: 'boolean' },
  { key: 'dnsseed', category: 'Connection', description: 'DNS Seed', tooltip: 'Query for peer addresses via DNS lookup, if low on addresses (default: 1 unless -connect used or -maxconnections=0)', inputType: 'boolean' },
  { key: 'externalip', category: 'Connection', description: 'External IP', tooltip: 'Specify your own public address', inputType: 'ipAddress' },
  { key: 'addresstype', category: 'Wallet', description: 'Address Type', tooltip: 'What type of addresses to use ("legacy", "p2sh-segwit", "bech32", or "bech32m", default: "bech32")', inputType: 'dropdown', isUseful: true, defaultValue: 'bech32', values: ['legacy', 'p2sh-segwit', 'bech32', 'bech32m'] },
  { key: 'avoidpartialspends', category: 'Wallet', description: 'Avoid Partial Spends', tooltip: 'Group outputs by address, selecting many (possibly all) or none, instead of selecting on a per-output basis. Privacy is improved as addresses are mostly swept with fewer transactions and outputs are aggregated in clean change addresses. Always enabled for wallets with "avoid_reuse" enabled, otherwise default: 0.', inputType: 'boolean' },
  { key: 'changetype', category: 'Wallet', description: 'Change Address Type', tooltip: 'What type of change to use ("legacy", "p2sh-segwit", "bech32", or "bech32m"). Default is "legacy" when -addresstype=legacy, else it is an implementation detail.', inputType: 'dropdown', values: ['legacy', 'p2sh-segwit', 'bech32', 'bech32m'] },
  { key: 'keypool', category: 'Wallet', description: 'Key Pool Size', tooltip: 'Set key pool size to <n> (default: 1000). Warning: Smaller sizes may increase the risk of losing funds when restoring from an old backup, if none of the addresses in the original keypool have been used.', inputType: 'number', defaultValue: '1000', min: 1 },
  { key: 'fallbackfee', category: 'Wallet', description: 'Fallback Fee Rate', tooltip: 'A fee rate (in BTC/kvB) that will be used when fee estimation has insufficient data. 0 to entirely disable the fallbackfee feature. (default: 0.00)', inputType: 'bitcoinAmount', isUseful: true, defaultValue: '0.0', unit: 'BTC/kvB' },
  { key: 'paytxfee', category: 'Wallet', description: 'Transaction Fee Rate', tooltip: 'Fee rate (in BTC/kvB) to add to transactions you send (default: 0.00)', inputType: 'bitcoinAmount', defaultValue: '0.0', unit: 'BTC/kvB' },
  { key: 'mintxfee', category: 'Wallet', description: 'Minimum TX Fee', tooltip: 'Fee rates (in BTC/kvB) smaller than this are considered zero fee for transaction creation (default: 0.00001)', inputType: 'bitcoinAmount', defaultValue: '0.00001', unit: 'BTC/kvB' },
  { key: 'walletdir', category: 'Wallet', description: 'Wallet Directory', tooltip: 'Specify directory to hold wallets (default: <datadir>/wallets if it exists, otherwise <datadir>)', inputType: 'directory' },
  { key: 'disablewallet', category: 'Wallet', description: 'Disable Wallet', tooltip: 'Do not load the wallet and disable wallet RPC calls', inputType: 'boolean' },
  { key: 'zmqpubsequence', category: 'ZeroMQ', description: 'ZMQ Sequence', tooltip: 'Enable publish hash block and tx sequence in <address>', inputType: 'network' },
  { key: 'zmqpubhashblock', category: 'ZeroMQ', description: 'ZMQ Hash Block', tooltip: 'Enable publish hash block in <address>', inputType: 'network' },
  { key: 'zmqpubrawtx', category: 'ZeroMQ', description: 'ZMQ Raw Transaction', tooltip: 'Enable publish raw transaction in <address>', inputType: 'network' },
  { key: 'zmqpubrawblock', category: 'ZeroMQ', description: 'ZMQ Raw Block', tooltip: 'Enable publish raw block in <address>', inputType: 'network' },
  { key: 'zmqpubhashtx', category: 'ZeroMQ', description: 'ZMQ Hash Transaction', tooltip: 'Enable publish hash transaction in <address>', inputType: 'network' },
  { key: 'server', category: 'RPC Server', description: 'RPC Server', tooltip: 'Accept command line and JSON-RPC commands', inputType: 'boolean', isUseful: true },
  { key: 'rpcuser', category: 'RPC Server', description: 'RPC Username', tooltip: 'Username for JSON-RPC connections', inputType: 'text', isUseful: true },
  { key: 'rpcpassword', category: 'RPC Server', description: 'RPC Password', tooltip: 'Password for JSON-RPC connections', inputType: 'text', isUseful: true },
  { key: 'rpcport', category: 'RPC Server', description: 'RPC Port', tooltip: 'Listen for JSON-RPC connections on <port> (default: 8332, testnet3: 18332, testnet4: 48332, signet: 38332, regtest: 18443)', inputType: 'number', isUseful: true, defaultValue: '8332', min: 1, max: 65535 },
  { key: 'rpcbind', category: 'RPC Server', description: 'RPC Bind Address', tooltip: 'Bind to given address to listen for JSON-RPC connections. Do not expose the RPC server to untrusted networks such as the public internet! This option is ignored unless -rpcallowip is also passed.', inputType: 'network' },
  { key: 'rpcallowip', category: 'RPC Server', description: 'RPC Allow IP', tooltip: 'Allow JSON-RPC connections from specified source. Valid values for <ip> are a single IP (e.g. 1.2.3.4), a network/netmask (e.g. 1.2.3.4/255.255.255.0), a network/CIDR (e.g. 1.2.3.4/24), all ipv4 (0.0.0.0/0), or all ipv6 (::/0). This option can be specified multiple times', inputType: 'network' },
  { key: 'rest', category: 'RPC Server', description: 'REST API', tooltip: 'Accept public REST requests (default: 0)', inputType: 'boolean', isUseful: true },
  { key: 'rpcthreads', category: 'RPC Server', description: 'RPC Threads', tooltip: 'Set the number of threads to service RPC calls (default: 16)', inputType: 'number', defaultValue: '16', min: 1 },
  { key: 'chain', category: 'Chain Selection', description: 'Blockchain Network', tooltip: 'Use the chain <chain> (default: main). Allowed values: main, test, testnet4, signet, regtest', inputType: 'dropdown', isUseful: true, defaultValue: 'main', values: ['main', 'test', 'testnet4', 'signet', 'regtest'] },
  { key: 'testnet', category: 'Chain Selection', description: 'Testnet3', tooltip: 'Use the testnet3 chain. Equivalent to -chain=test. Support for testnet3 is deprecated and will be removed in an upcoming release. Consider moving to testnet4 now by using -testnet4.', inputType: 'boolean' },
  { key: 'testnet4', category: 'Chain Selection', description: 'Testnet4', tooltip: 'Use the testnet4 chain. Equivalent to -chain=testnet4.', inputType: 'boolean' },
  { key: 'signet', category: 'Chain Selection', description: 'Signet', tooltip: 'Use the signet chain. Equivalent to -chain=signet. Note that the network is defined by the -signetchallenge parameter', inputType: 'boolean', isUseful: true },
  { key: 'regtest', category: 'Chain Selection', description: 'Regtest', tooltip: 'Use the regtest chain. Equivalent to -chain=regtest.', inputType: 'boolean' },
  { key: 'signetchallenge', category: 'Chain Selection', description: 'Signet Challenge', tooltip: 'Blocks must satisfy the given script to be considered valid (only for signet networks; defaults to the global default signet test network challenge)', inputType: 'text' },
  { key: 'minrelaytxfee', category: 'Node Relay', description: 'Min Relay TX Fee', tooltip: 'Fees (in BTC/kvB) smaller than this are considered zero fee for relaying, mining and transaction creation (default: 0.000001)', inputType: 'bitcoinAmount', defaultValue: '0.000001', unit: 'BTC/kvB' },
  { key: 'datacarrier', category: 'Node Relay', description: 'Data Carrier', tooltip: 'Relay and mine data carrier transactions (default: 1)', inputType: 'boolean' },
  { key: 'bytespersigop', category: 'Node Relay', description: 'Bytes Per Sigop', tooltip: 'Equivalent bytes per sigop in transactions for relay and mining (default: 20)', inputType: 'number', defaultValue: '20', min: 1 },
  { key: 'blockmaxweight', category: 'Block Creation', description: 'Block Max Weight', tooltip: 'Set maximum BIP141 block weight (default: 4000000)', inputType: 'number', defaultValue: '4000000', min: 1 },
  { key: 'blockmintxfee', category: 'Block Creation', description: 'Block Min TX Fee', tooltip: 'Set lowest fee rate (in BTC/kvB) for transactions to be included in block creation. (default: 0.00000001)', inputType: 'bitcoinAmount', defaultValue: '0.00000001', unit: 'BTC/kvB' },
  { key: 'alertnotify', category: 'General', description: 'Alert Notify Command', tooltip: 'Execute command when an alert is raised (%s in cmd is replaced by message)', inputType: 'command' },
  { key: 'blocknotify', category: 'General', description: 'Block Notify Command', tooltip: 'Execute command when the best block changes (%s in cmd is replaced by block hash)', inputType: 'command' },
  { key: 'startupnotify', category: 'General', description: 'Startup Notify Command', tooltip: 'Execute command on startup.', inputType: 'command' },
  { key: 'shutdownnotify', category: 'General', description: 'Shutdown Notify Command', tooltip: 'Execute command immediately before beginning shutdown. The need for shutdown may be urgent, so be careful not to delay it long.', inputType: 'command' },
  { key: 'reindex', category: 'General', description: 'Reindex Blockchain', tooltip: 'If enabled, wipe chain state and block index, and rebuild them from blk*.dat files on disk. Also wipe and rebuild other optional indexes that are active.', inputType: 'boolean' },
  { key: 'loadblock', category: 'General', description: 'Load Block File', tooltip: 'Imports blocks from external file on startup', inputType: 'file' },
  { key: 'settings', category: 'General', description: 'Settings File', tooltip: 'Specify path to dynamic settings data file. Can be disabled with -nosettings. (default: settings.json)', inputType: 'file', defaultValue: 'settings.json' },
  { key: 'includeconf', category: 'General', description: 'Include Config File', tooltip: 'Specify additional configuration file, relative to the -datadir path (only useable from configuration file, not command line)', inputType: 'file' },
  { key: 'allowignoredconf', category: 'General', description: 'Allow Ignored Config', tooltip: 'For backwards compatibility, treat an unused bitcoin.conf file in the datadir as a warning, not an error.', inputType: 'boolean' },
  { key: 'blockreconstructionextratxn', category: 'General', description: 'Block Reconstruction Extra Txn', tooltip: 'Extra transactions to keep in memory for compact block reconstructions (default: 100)', inputType: 'number', defaultValue: '100', min: 0 },
  { key: 'blocksxor', category: 'General', description: 'Blocks XOR', tooltip: 'Whether an XOR-key applies to blocksdir *.dat files. The created XOR-key will be zeros for an existing blocksdir or when `-blocksxor=0` is set, and random for a freshly initialized blocksdir. (default: 1)', inputType: 'boolean' },
  { key: 'daemonwait', category: 'General', description: 'Daemon Wait', tooltip: 'Wait for initialization to be finished before exiting. This implies -daemon (default: 0)', inputType: 'boolean' },
  { key: 'persistmempoolv1', category: 'General', description: 'Persist Mempool V1', tooltip: 'Whether a mempool.dat file created by -persistmempool or the savemempool RPC will be written in the legacy format (version 1) or the current format (version 2). This temporary option will be removed in the future. (default: 0)', inputType: 'boolean' },
  { key: 'reindex-chainstate', category: 'General', description: 'Reindex Chainstate', tooltip: 'If enabled, wipe chain state, and rebuild it from blk*.dat files on disk. If an assumeutxo snapshot was loaded, its chainstate will be wiped as well. The snapshot can then be reloaded via RPC.', inputType: 'boolean' },
  { key: 'persistmempool', category: 'General', description: 'Persist Mempool', tooltip: 'Whether to save the mempool on shutdown and load on restart (default: 1)', inputType: 'boolean' },
  { key: 'mempoolexpiry', category: 'General', description: 'Mempool Expiry', tooltip: 'Do not keep transactions in the mempool longer than <n> hours (default: 336)', inputType: 'number', defaultValue: '336', unit: 'hours', min: 1 },
  { key: 'maxorphantx', category: 'General', description: 'Max Orphan Transactions', tooltip: 'Keep at most <n> unconnectable transactions in memory (default: 100)', inputType: 'number', defaultValue: '100', min: 0 },
  { key: 'blocksonly', category: 'General', description: 'Blocks Only', tooltip: 'Whether to reject transactions from network peers. Disables automatic broadcast and rebroadcast of transactions, unless the source peer has the "forcerelay" permission. (default: 0)', inputType: 'boolean' },
  { key: 'coinstatsindex', category: 'General', description: 'Coin Stats Index', tooltip: 'Maintain coinstats index used by the gettxoutsetinfo RPC (default: 0)', inputType: 'boolean' },
  { key: 'blockfilterindex', category: 'General', description: 'Block Filter Index', tooltip: 'Maintain an index of compact filters by block (default: 0, values: basic). If <type> is not supplied or if <type> = 1, indexes for all known types are enabled.', inputType: 'dropdown', defaultValue: '0', values: ['0', '1', 'basic'] },
  { key: 'seednode', category: 'Connection', description: 'Seed Node', tooltip: 'Connect to a node to retrieve peer addresses, and disconnect. This option can be specified multiple times to connect to multiple nodes.', inputType: 'ipAddress' },
  { key: 'timeout', category: 'Connection', description: 'Connection Timeout', tooltip: 'Specify socket connection timeout in milliseconds. If an initial attempt to connect is unsuccessful after this amount of time, drop it (minimum: 1, default: 5000)', inputType: 'number', defaultValue: '5000', unit: 'ms', min: 1 },
  { key: 'maxreceivebuffer', category: 'Connection', description: 'Max Receive Buffer', tooltip: 'Maximum per-connection receive buffer, <n>*1000 bytes (default: 5000)', inputType: 'number', defaultValue: '5000', unit: 'KB', min: 1 },
  { key: 'maxsendbuffer', category: 'Connection', description: 'Max Send Buffer', tooltip: 'Maximum per-connection memory usage for the send buffer, <n>*1000 bytes (default: 1000)', inputType: 'number', defaultValue: '1000', unit: 'KB', min: 1 },
  { key: 'maxuploadtarget', category: 'Connection', description: 'Max Upload Target', tooltip: 'Tries to keep outbound traffic under the given target per 24h. Limit does not apply to peers with "download" permission or blocks created within past week. 0 = no limit (default: 0M).', inputType: 'number', defaultValue: '0', unit: 'MB', min: 0 },
  { key: 'bantime', category: 'Connection', description: 'Ban Time', tooltip: 'Default duration (in seconds) of manually configured bans (default: 86400)', inputType: 'number', defaultValue: '86400', unit: 'seconds', min: 1 },
  { key: 'fixedseeds', category: 'Connection', description: 'Fixed Seeds', tooltip: 'Allow fixed seeds if DNS seeds do not provide peers (default: 1)', inputType: 'boolean' },
  { key: 'forcednsseed', category: 'Connection', description: 'Force DNS Seed', tooltip: 'Always query for peer addresses via DNS lookup (default: 0)', inputType: 'boolean' },
  { key: 'onlynet', category: 'Connection', description: 'Only Network', tooltip: 'Make automatic outbound connections only to network <net> (ipv4, ipv6, onion, i2p, cjdns). Can be specified multiple times.', inputType: 'dropdown', values: ['ipv4', 'ipv6', 'onion', 'i2p', 'cjdns'] },
  { key: 'onion', category: 'Connection', description: 'Tor Proxy', tooltip: 'Use separate SOCKS5 proxy to reach peers via Tor onion services, set -noonion to disable (default: -proxy). May be a local file path prefixed with "unix:".', inputType: 'network' },
  { key: 'listenonion', category: 'Connection', description: 'Listen on Onion', tooltip: 'Automatically create Tor onion service (default: 1)', inputType: 'boolean' },
  { key: 'torcontrol', category: 'Connection', description: 'Tor Control', tooltip: 'Tor control host and port to use if onion listening enabled (default: 127.0.0.1:9051). If no port is specified, the default port of 9051 will be used.', inputType: 'network' },
  { key: 'torpassword', category: 'Connection', description: 'Tor Password', tooltip: 'Tor control port password (default: empty)', inputType: 'text' },
  { key: 'i2psam', category: 'Connection', description: 'I2P SAM Proxy', tooltip: 'I2P SAM proxy to reach I2P peers and accept I2P connections (default: none)', inputType: 'network' },
  { key: 'networkactive', category: 'Connection', description: 'Network Active', tooltip: 'Enable all P2P network activity (default: 1). Can be changed by the setnetworkactive RPC command', inputType: 'boolean' },
  { key: 'whitelist', category: 'Connection', description: 'Whitelist', tooltip: 'Add permission flags to the peers using the given IP address or CIDR-notated network. Uses the same permissions as -whitebind.', inputType: 'network' },
  { key: 'whitebind', category: 'Connection', description: 'White Bind', tooltip: 'Bind to the given address and add permission flags to the peers connecting to it. Use [host]:port notation for IPv6.', inputType: 'network' },
  { key: 'asmap', category: 'Connection', description: 'AS Map', tooltip: 'Specify asn mapping used for bucketing of the peers (default: ip_asn.map). Relative paths will be prefixed by the net-specific datadir location.', inputType: 'file', defaultValue: 'ip_asn.map' },
  { key: 'cjdnsreachable', category: 'Connection', description: 'CJDNS Reachable', tooltip: 'If set, then this host is configured for CJDNS (connecting to fc00::/8 addresses would lead us to the CJDNS network, see doc/cjdns.md) (default: 0)', inputType: 'boolean' },
  { key: 'i2pacceptincoming', category: 'Connection', description: 'I2P Accept Incoming', tooltip: 'Whether to accept inbound I2P connections (default: 1). Ignored if -i2psam is not set. Listening for inbound I2P connections is done through the SAM proxy, not by binding to a local address and port.', inputType: 'boolean' },
  { key: 'natpmp', category: 'Connection', description: 'NAT-PMP', tooltip: 'Use PCP or NAT-PMP to map the listening port (default: 0)', inputType: 'boolean' },
  { key: 'proxyrandomize', category: 'Connection', description: 'Proxy Randomize', tooltip: 'Randomize credentials for every proxy connection. This enables Tor stream isolation (default: 1)', inputType: 'boolean' },
  { key: 'v2transport', category: 'Connection', description: 'V2 Transport', tooltip: 'Support v2 transport (default: 1)', inputType: 'boolean' },
  { key: 'wallet', category: 'Wallet', description: 'Wallet Path', tooltip: 'Specify wallet path to load at startup. Can be used multiple times to load multiple wallets. Path is to a directory containing wallet data and log files.', inputType: 'file' },
  { key: 'walletnotify', category: 'Wallet', description: 'Wallet Notify Command', tooltip: 'Execute command when a wallet transaction changes. %s in cmd is replaced by TxID, %w is replaced by wallet name, %b is replaced by the hash of the block including the transaction.', inputType: 'command' },
  { key: 'walletbroadcast', category: 'Wallet', description: 'Wallet Broadcast', tooltip: 'Make the wallet broadcast transactions (default: 1)', inputType: 'boolean' },
  { key: 'walletrbf', category: 'Wallet', description: 'Wallet RBF', tooltip: 'Send transactions with full-RBF opt-in enabled (RPC only, default: 1)', inputType: 'boolean' },
  { key: 'spendzeroconfchange', category: 'Wallet', description: 'Spend Zero Conf Change', tooltip: 'Spend unconfirmed change when sending transactions (default: 1)', inputType: 'boolean' },
  { key: 'txconfirmtarget', category: 'Wallet', description: 'TX Confirm Target', tooltip: 'If paytxfee is not set, include enough fee so transactions begin confirmation on average within n blocks (default: 6)', inputType: 'number', defaultValue: '6', unit: 'blocks', min: 1 },
  { key: 'consolidatefeerate', category: 'Wallet', description: 'Consolidate Fee Rate', inputType: 'bitcoinAmount', defaultValue: '0.0001', unit: 'BTC/kvB', tooltip: "The maximum feerate (in BTC/kvB) at which transaction building may use more inputs than strictly necessary so that the wallet's UTXO pool can be reduced (default: 0.0001)." },
  { key: 'discardfee', category: 'Wallet', description: 'Discard Fee', tooltip: 'The fee rate (in BTC/kvB) that indicates your tolerance for discarding change by adding it to the fee (default: 0.0001).', inputType: 'bitcoinAmount', defaultValue: '0.0001', unit: 'BTC/kvB' },
  { key: 'maxapsfee', category: 'Wallet', description: 'Max APS Fee', tooltip: 'Spend up to this amount in additional (absolute) fees (in BTC) if it allows the use of partial spend avoidance (default: 0.00)', inputType: 'bitcoinAmount', defaultValue: '0.0', unit: 'BTC' },
  { key: 'signer', category: 'Wallet', description: 'External Signer', tooltip: 'External signing tool, see doc/external-signer.md', inputType: 'command' },
  { key: 'rpcauth', category: 'RPC Server', description: 'RPC Auth', tooltip: 'Username and HMAC-SHA-256 hashed password for JSON-RPC connections. The field userpw comes in the format: USERNAME:SALT$HASH.', inputType: 'text' },
  { key: 'rpccookiefile', category: 'RPC Server', description: 'RPC Cookie File', tooltip: 'Location of the auth cookie. Relative paths will be prefixed by a net-specific datadir location. (default: data dir)', inputType: 'file' },
  { key: 'rpcwhitelist', category: 'RPC Server', description: 'RPC Whitelist', tooltip: 'Set a whitelist to filter incoming RPC calls for a specific user. The field whitelist comes in the format: USERNAME:rpc1,rpc2,...,rpcN.', inputType: 'text' },
  { key: 'rpccookieperms', category: 'RPC Server', description: 'RPC Cookie Permissions', tooltip: 'Set permissions on the RPC auth cookie file so that it is readable by [owner|group|all] (default: owner [via umask 0077])', inputType: 'dropdown', defaultValue: 'owner', values: ['owner', 'group', 'all'] },
  { key: 'rpcwhitelistdefault', category: 'RPC Server', description: 'RPC Whitelist Default', tooltip: 'Sets default behavior for rpc whitelisting. Unless rpcwhitelistdefault is set to 0, if any -rpcwhitelist is set, the rpc server acts as if all rpc users are subject to empty-unless-otherwise-specified whitelists. If rpcwhitelistdefault is set to 1 and no -rpcwhitelist is set, rpc server acts as if all rpc users are subject to empty whitelists.', inputType: 'boolean' },
  { key: 'zmqpubhashblockhwm', category: 'ZeroMQ', description: 'ZMQ Hash Block HWM', tooltip: 'Set publish hash block outbound message high water mark (default: 1000)', inputType: 'number', defaultValue: '1000', min: 1 },
  { key: 'zmqpubhashtxhwm', category: 'ZeroMQ', description: 'ZMQ Hash TX HWM', tooltip: 'Set publish hash transaction outbound message high water mark (default: 1000)', inputType: 'number', defaultValue: '1000', min: 1 },
  { key: 'zmqpubrawblockhwm', category: 'ZeroMQ', description: 'ZMQ Raw Block HWM', tooltip: 'Set publish raw block outbound message high water mark (default: 1000)', inputType: 'number', defaultValue: '1000', min: 1 },
  { key: 'zmqpubrawtxhwm', category: 'ZeroMQ', description: 'ZMQ Raw TX HWM', tooltip: 'Set publish raw transaction outbound message high water mark (default: 1000)', inputType: 'number', defaultValue: '1000', min: 1 },
  { key: 'zmqpubsequencehwm', category: 'ZeroMQ', description: 'ZMQ Sequence HWM', tooltip: 'Set publish hash sequence message high water mark (default: 1000)', inputType: 'number', defaultValue: '1000', min: 1 },
  { key: 'signetblocktime', category: 'Chain Selection', description: 'Signet Block Time', tooltip: 'Difficulty adjustment will target a block time of the given amount in seconds (only for custom signet networks, must have -signetchallenge set; defaults to 10 minutes)', inputType: 'number', defaultValue: '600', unit: 'seconds', min: 1 },
  { key: 'signetseednode', category: 'Chain Selection', description: 'Signet Seed Node', tooltip: 'Specify a seed node for the signet network, in the hostname[:port] format, e.g. sig.net:1234 (may be used multiple times)', inputType: 'ipAddress' },
  { key: 'datacarriersize', category: 'Node Relay', description: 'Data Carrier Size', tooltip: 'Relay and mine transactions whose data-carrying raw scriptPubKey is of this size or less (default: 4000000)', inputType: 'number', defaultValue: '4000000', unit: 'bytes', min: 1 },
  { key: 'permitbaremultisig', category: 'Node Relay', description: 'Permit Bare Multisig', tooltip: 'Relay transactions creating non-P2SH multisig outputs (default: 1)', inputType: 'boolean' },
  { key: 'whitelistforcerelay', category: 'Node Relay', description: 'Whitelist Force Relay', tooltip: 'Add "forcerelay" permission to whitelisted peers with default permissions. This will relay transactions even if the transactions were already in the mempool. (default: 0)', inputType: 'boolean' },
  { key: 'whitelistrelay', category: 'Node Relay', description: 'Whitelist Relay', tooltip: 'Add "relay" permission to whitelisted peers with default permissions. This will accept relayed transactions even when not relaying transactions (default: 1)', inputType: 'boolean' },
  { key: 'peerblockfilters', category: 'Node Relay', description: 'Peer Block Filters', tooltip: 'Serve compact block filters to peers per BIP 157 (default: 0)', inputType: 'boolean' },
  { key: 'peerbloomfilters', category: 'Node Relay', description: 'Peer Bloom Filters', tooltip: 'Support filtering of blocks and transaction with bloom filters (default: 0)', inputType: 'boolean' },
  { key: 'blockreservedweight', category: 'Block Creation', description: 'Block Reserved Weight', tooltip: 'Reserve space for the fixed-size block header plus the largest coinbase transaction the mining software may add to the block. (default: 8000).', inputType: 'number', defaultValue: '8000', min: 0 },
  { key: 'debug', category: 'Debugging', description: 'Debug Categories', tooltip: 'Output debug and trace logging. If not supplied or if 1 or "all", output all debug logging. Other valid values: addrman, bench, blockstorage, cmpctblock, coindb, estimatefee, http, i2p, ipc, leveldb, libevent, mempool, mempoolrej, net, proxy, prune, qt, rand, reindex, rpc, scan, selectcoins, tor, txpackages, txreconciliation, validation, walletdb, zmq.', inputType: 'text' },
  { key: 'debugexclude', category: 'Debugging', description: 'Debug Exclude', tooltip: 'Exclude debug and trace logging for a category. Can be used in conjunction with -debug=1 to output debug and trace logging for all categories except the specified category.', inputType: 'text' },
  { key: 'printtoconsole', category: 'Debugging', description: 'Print To Console', tooltip: 'Send trace/debug info to console (default: 1 when no -daemon. To disable logging to file, set -nodebuglogfile)', inputType: 'boolean' },
  { key: 'logips', category: 'Debugging', description: 'Log IP Addresses', tooltip: 'Include IP addresses in debug output (default: 0)', inputType: 'boolean' },
  { key: 'logtimestamps', category: 'Debugging', description: 'Log Timestamps', tooltip: 'Prepend debug output with timestamp (default: 1)', inputType: 'boolean' },
  { key: 'shrinkdebugfile', category: 'Debugging', description: 'Shrink Debug File', tooltip: 'Shrink debug.log file on client startup (default: 1 when no -debug)', inputType: 'boolean' },
  { key: 'loglevelalways', category: 'Debugging', description: 'Log Level Always', tooltip: 'Always prepend a category and level (default: 0)', inputType: 'boolean' },
  { key: 'logsourcelocations', category: 'Debugging', description: 'Log Source Locations', tooltip: 'Prepend debug output with name of the originating source location (source file, line number and function name) (default: 0)', inputType: 'boolean' },
  { key: 'logthreadnames', category: 'Debugging', description: 'Log Thread Names', tooltip: 'Prepend debug output with name of the originating thread (default: 0)', inputType: 'boolean' },
  { key: 'debuglogfile', category: 'Debugging', description: 'Debug Log File', tooltip: 'Specify location of debug log file (default: debug.log). Relative paths will be prefixed by a net-specific datadir location. Pass -nodebuglogfile to disable writing the log to a file.', inputType: 'file', defaultValue: 'debug.log' },
  { key: 'maxtxfee', category: 'Debugging', description: 'Max TX Fee', tooltip: 'Maximum total fees (in BTC) to use in a single wallet transaction; setting this too low may abort large transactions (default: 0.10)', inputType: 'bitcoinAmount', defaultValue: '0.1', unit: 'BTC' },
  { key: 'uacomment', category: 'Debugging', description: 'User Agent Comment', tooltip: 'Append comment to the user agent string', inputType: 'text' },
];

/** The enforcer options the configurator offers. */
export const enforcerConfOptions: EnforcerConfOption[] = [
  { key: 'data-dir', category: 'General', description: 'Data Directory', tooltip: 'Directory to store wallet + drivechain + validator data.', inputType: 'path' },
  { key: 'enable-block-template-server', category: 'General', description: 'Enable Block Template Server', tooltip: 'Serve getblocktemplate to miners. Needs the mempool.', inputType: 'boolean', isUseful: true },
  { key: 'enable-mempool', category: 'General', description: 'Enable Mempool', tooltip: 'If enabled, keeps a mempool. The block template server needs it.', inputType: 'boolean', isUseful: true },
  { key: 'log-format', category: 'Logging', description: 'Log Format', tooltip: 'Format for log output.', inputType: 'select', defaultValue: 'compact', values: ['compact', 'full', 'json', 'pretty'] },
  { key: 'log-level', category: 'Logging', description: 'Log Level', tooltip: 'Log level. Logs from most dependencies are filtered one level below the specified log level. Logger output is further configurable via the RUST_LOG environment variable.', inputType: 'select', defaultValue: 'DEBUG', values: ['TRACE', 'DEBUG', 'INFO', 'WARN', 'ERROR'] },
  { key: 'max-log-files', category: 'Logging', description: 'Max Log Files', tooltip: 'Maximum number of log files to retain. Older log files will be deleted.', inputType: 'number', defaultValue: '10' },
  { key: 'max-log-file-size-mb', category: 'Logging', description: 'Max Log File Size (MB)', tooltip: 'Maximum size of a log file in megabytes. If exceeded, the log file will be rotated.', inputType: 'number', defaultValue: '100' },
  { key: 'log-directory', category: 'Logging', description: 'Log Directory', tooltip: 'Directory for log files.', inputType: 'path' },
  { key: 'log-rotation', category: 'Logging', description: 'Log Rotation', tooltip: 'Log file rotation frequency. If set, a new log file will be created at the specified interval.', inputType: 'select', defaultValue: 'never', values: ['never', 'daily', 'hourly', 'minutely'] },
  { key: 'node-rpc-addr', category: 'Node RPC', description: 'Node RPC Address', tooltip: 'Bitcoin Core RPC address. Automatically inherited from your Bitcoin Core configuration.', inputType: 'text', isReadOnly: true, defaultValue: '127.0.0.1:18443' },
  { key: 'node-rpc-cookie-path', category: 'Node RPC', description: 'Cookie Path', tooltip: 'Path to Bitcoin Core cookie file. Cannot be set together with user + password.', inputType: 'path' },
  { key: 'node-rpc-user', category: 'Node RPC', description: 'RPC User', tooltip: 'RPC username for Bitcoin Core. Automatically inherited from your Bitcoin Core configuration.', inputType: 'text', isReadOnly: true },
  { key: 'node-rpc-pass', category: 'Node RPC', description: 'RPC Password', tooltip: 'RPC password for Bitcoin Core. Automatically inherited from your Bitcoin Core configuration.', inputType: 'text', isReadOnly: true },
  { key: 'node-blocks-dir', category: 'Node RPC', description: 'Blocks Directory', tooltip: 'Path to the Bitcoin Core blocks directory.', inputType: 'path' },
  { key: 'node-zmq-addr-sequence', category: 'Node RPC', description: 'ZMQ Sequence Address', tooltip: 'Bitcoin node ZMQ endpoint for `sequence`. If not set, the enforcer tries to find it via bitcoin-cli getzmqnotifications.', inputType: 'text' },
  { key: 'serve-rpc-addr', category: 'Server', description: 'RPC Address', tooltip: 'Address to serve RPCs such as getblocktemplate.', inputType: 'text', defaultValue: '127.0.0.1:8122' },
  { key: 'serve-grpc-addr', category: 'Server', description: 'gRPC Address', tooltip: 'Address to serve gRPCs.', inputType: 'text', defaultValue: '127.0.0.1:50051' },
  { key: 'wallet-full-scan', category: 'Wallet', description: 'Full Scan on Startup', tooltip: 'If true, the wallet will perform a full scan of the blockchain on startup, before proceeding with normal operations.', inputType: 'boolean' },
  { key: 'wallet-auto-create', category: 'Wallet', description: 'Auto Create Wallet', tooltip: 'If no existing wallet is found, automatically create and load a new, unencrypted wallet from a randomly generated BIP39 mnemonic.', inputType: 'boolean' },
  { key: 'wallet-esplora-url', category: 'Wallet', description: 'Esplora API URL', tooltip: 'URL of the Esplora server to use for the wallet. Network defaults: Signet: https://explorer.signet.drivechain.info/api, Mainnet: https://esplora.mainnet.drivechain.info, eCash: whatever the published network catalog lists. Regtest has no default — the enforcer runs with wallet-sync-source=disabled instead.', inputType: 'url', isUseful: true },
  { key: 'wallet-electrum-host', category: 'Wallet', description: 'Electrum Host', tooltip: 'Electrum server host. Network defaults: Signet: node.signet.drivechain.info, Regtest: 127.0.0.1', inputType: 'text' },
  { key: 'wallet-electrum-port', category: 'Wallet', description: 'Electrum Port', tooltip: 'Electrum server port. Network defaults: Signet: 50001, Regtest: 60401', inputType: 'number' },
  { key: 'wallet-skip-periodic-sync', category: 'Wallet', description: 'Skip Periodic Sync', tooltip: 'Skip the periodic wallet sync task. Useful if the wallet is large and periodic syncs are not feasible.', inputType: 'boolean' },
  { key: 'wallet-sync-source', category: 'Wallet', description: 'Sync Source', tooltip: 'The source of the wallet sync. Electrum: Electrum protocol, Esplora: REST to Esplora server (mempool.space API), Disabled: Only synced by new blocks.', inputType: 'select', isUseful: true, defaultValue: 'esplora', values: ['esplora', 'electrum', 'disabled'] },
  { key: 'wallet-seed-file', category: 'Wallet', description: 'Seed File Path', tooltip: 'Path to a file containing exactly 12 space-separated BIP39 mnemonic words.', inputType: 'path' },
  { key: 'signet-miner-script-path', category: 'Signet Miner', description: 'Mining Script Path', tooltip: 'Path to the Python mining script from Bitcoin Core. If not set, downloaded from GitHub.', inputType: 'path' },
  { key: 'signet-miner-script-debug', category: 'Signet Miner', description: 'Debug Mode', tooltip: 'If true, the signet mining script is run with --debug flag.', inputType: 'boolean' },
  { key: 'signet-miner-bitcoin-util-path', category: 'Signet Miner', description: 'bitcoin-util Path', tooltip: 'Path to the Bitcoin Core bitcoin-util binary.', inputType: 'path', defaultValue: 'bitcoin-util' },
  { key: 'signet-miner-bitcoin-cli-path', category: 'Signet Miner', description: 'bitcoin-cli Path', tooltip: 'Path to the Bitcoin Core bitcoin-cli binary.', inputType: 'path', defaultValue: 'bitcoin-cli' },
  { key: 'exit-after-sync', category: 'Advanced', description: 'Exit After Sync', tooltip: 'Exit after syncing to the specified block height. If set to 0, exit after syncing to the tip. Can be used for benchmarking sync speeds.', inputType: 'number' },
];
