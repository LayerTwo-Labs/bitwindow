import { describe, expect, it } from 'vitest';
import {
  type ConsoleService,
  coreCall,
  determineService,
  enforcerCall,
  historyMatches,
  indentJson,
  matchCompletions,
  paramsJson,
  parseConsoleArgs,
  parseHelp,
  resultText,
  schemaMethods,
  splitCommand,
} from '@/lib/console';
import {
  addFileLines,
  addProcessLines,
  isSpam,
  logTargets,
  logTime,
  maxLogLines,
  parseAnsi,
  parseLogLine,
  stripLogTimestamp,
} from '@/lib/logs';

const service = (name: string, commands: string[]): ConsoleService => ({ name, commands, execute: async () => '' });

describe('parseConsoleArgs', () => {
  it('splits on spaces and keeps quoted words and JSON spans whole', () => {
    expect(parseConsoleArgs('a "b c" \'d "e"\' f')).toEqual(['a', 'b c', 'd "e"', 'f']);
    expect(parseConsoleArgs('[{"a": "x y"}, 2] {"k": [1, 2]}')).toEqual(['[{"a": "x y"}, 2]', '{"k": [1, 2]}']);
    expect(parseConsoleArgs('x \\"y\\"')).toEqual(['x', '"y"']);
    expect(parseConsoleArgs('a {"open": 1 ')).toEqual(['a', '{"open": 1']);
    expect(parseConsoleArgs('   ')).toEqual([]);
    expect(parseConsoleArgs('""')).toEqual(['']);
  });

  it('keeps a quoted number, boolean or null as text', () => {
    const params = (line: string) => paramsJson(splitCommand(line).args);
    expect(params('getnewaddress "123" \'true\' "null" 7 false')).toBe('["123","true","null",7,false]');
    expect(params('getnewaddress "my label" \'"x"\'')).toBe('["my label","\\"x\\""]');
    expect(params(`send '{"a": 1}' '[2]'`)).toBe('[{"a":1},[2]]');
    expect(params('getnewaddress a"1"')).toBe('["a1"]');
  });

  it('splits a line into the command and its arguments', () => {
    expect(splitCommand('  getblock  abc 2 ')).toEqual({ command: 'getblock', args: ['abc', '2'] });
    expect(splitCommand('getblockchaininfo')).toEqual({ command: 'getblockchaininfo', args: [] });
  });
});

describe('parseHelp', () => {
  it('reads Core help and the COMMANDS section of a Rust or Go CLI', () => {
    const core = '== Blockchain ==\ngetbestblockhash\ngetblock "blockhash" ( verbosity )\n  continued line\n\n== Wallet ==\ngetnewaddress ( "label" )';
    expect(parseHelp(core)).toEqual(['getbestblockhash', 'getblock', 'getnewaddress']);
    const rust = 'Usage: thunder-cli\n\nCommands:\n  balance  Get balance\n      more text\n  get-block  Get a block\n\nOptions:\n  --rpc-url <URL>';
    expect(parseHelp(rust)).toEqual(['balance', 'get-block']);
  });
});

describe('service routing, history and completion', () => {
  const core = service('bitcoin-cli', ['bitcoin-cli', 'help', 'getblock']);
  const thunder = service('thunder-cli', ['thunder-cli', 'help', 'balance']);

  it('sends a name two CLIs publish to the CLI the user last used', () => {
    expect(determineService([core, thunder], null, 'help')).toBe(core);
    expect(determineService([core, thunder], thunder, 'help')).toBe(thunder);
    expect(determineService([core, thunder], null, 'balance')).toBe(thunder);
    expect(determineService([core, thunder], thunder, 'unknown')).toBe(thunder);
    expect(determineService([core, thunder], null, 'unknown')).toBe(core);
  });

  it('narrows the history to the seed and lists each entry once, oldest first', () => {
    const history = ['generate 1', 'getblock a', 'generate 1', 'generate 2'];
    expect(historyMatches(history, 'gen')).toEqual(['generate 1', 'generate 2']);
    expect(historyMatches(history, '')).toEqual(['getblock a', 'generate 1', 'generate 2']);
  });

  it('completes the first word, prefix matches first', () => {
    const all = [core, thunder].flatMap((s) => s.commands.map((command) => ({ command, service: s })));
    expect(matchCompletions(all, 'b').map((c) => c.command)).toEqual(['bitcoin-cli', 'balance', 'getblock']);
    expect(matchCompletions(all, 'lock').map((c) => c.command)).toEqual(['getblock']);
    expect(matchCompletions(all, 'getblock ')).toEqual([]);
    expect(matchCompletions(all, 'help')).toEqual([]);
  });
});

describe('Core calls', () => {
  it('turns arguments into JSON params and reads -named and -rpcwallet', () => {
    expect(coreCall(['getblockchaininfo'])).toEqual({ method: 'getblockchaininfo', paramsJson: '', wallet: '' });
    expect(coreCall(['getblock', 'abc', '2'])).toEqual({ method: 'getblock', paramsJson: '["abc",2]', wallet: '' });
    expect(coreCall(['-rpcwallet=miner', 'getnewaddress', '', 'bech32'])).toEqual({
      method: 'getnewaddress',
      paramsJson: '["","bech32"]',
      wallet: 'miner',
    });
    expect(coreCall(['-named', 'getblock', 'blockhash=abc', 'verbosity=2'])).toEqual({
      method: 'getblock',
      paramsJson: '{"blockhash":"abc","verbosity":2}',
      wallet: '',
    });
    expect(paramsJson(['[1,2]', 'true', 'x'])).toBe('[[1,2],true,"x"]');
  });

  it('refuses an option the web cannot take and a missing method', () => {
    expect(() => coreCall(['-getinfo'])).toThrow('does not take the option -getinfo');
    expect(() => coreCall([])).toThrow('too few parameters');
    expect(() => coreCall(['-named', 'getblock', 'abc'])).toThrow("no '='");
  });

  it('prints a result as bitcoin-cli does and keeps number literals', () => {
    expect(resultText('"bcrt1qxyz"')).toBe('bcrt1qxyz');
    expect(resultText('null')).toBe('');
    expect(resultText('12')).toBe('12');
    expect(resultText('{"amount":0.00001000,"list":[],"o":{},"s":"a,b:{"}')).toBe(
      '{\n  "amount": 0.00001000,\n  "list": [],\n  "o": {},\n  "s": "a,b:{"\n}',
    );
    expect(indentJson('[1,[2]]')).toBe('[\n  1,\n  [\n    2\n  ]\n]');
    expect(resultText('not json')).toBe('not json');
  });
});

describe('enforcer and sidechain calls', () => {
  it('reads the method and body of an enforcer-cli line', () => {
    expect(enforcerCall('enforcer-cli', [])).toBeNull();
    expect(enforcerCall('enforcer-cli', ['cusf.mainchain.v1.ValidatorService/GetChainTip'])).toEqual({
      method: 'cusf.mainchain.v1.ValidatorService/GetChainTip',
      body: '{}',
    });
    expect(enforcerCall('cusf.mainchain.v1.ValidatorService/GetBlockInfo', ['{"a":', '1}'])).toEqual({
      method: 'cusf.mainchain.v1.ValidatorService/GetBlockInfo',
      body: '{"a": 1}',
    });
  });

  it('lists the methods of an openapi schema', () => {
    expect(schemaMethods('{"paths":{"get_block":{},"balance":{}}}')).toEqual(['balance', 'get_block']);
  });
});

describe('logs', () => {
  it('lists BitWindow, Core, the enforcer and each sidechain', () => {
    const targets = logTargets([
      { name: 'thunder', displayName: 'Thunder', chainLayer: 2, slot: 9, downloaded: true },
      { name: 'photon', displayName: 'Photon', chainLayer: 2, slot: 99, downloaded: false },
      { name: 'bitnames', displayName: 'BitNames', chainLayer: 2, slot: 2, downloaded: true },
      { name: 'bitcoind', displayName: 'Bitcoin Core', chainLayer: 1, slot: 0, downloaded: true },
      { name: 'enforcer', displayName: 'BIP300301 Enforcer', chainLayer: 1, slot: 0, downloaded: true },
    ]);
    expect(targets.map((t) => t.title)).toEqual([
      'Bitwindow Logs',
      'Bitcoin Core Logs',
      'BIP300301 Enforcer Logs',
      'BitNames Logs',
      'Thunder Logs',
    ]);
  });

  it('splits a file line into its source, its time and its message', () => {
    expect(parseLogLine('[frontend] 00:15:18.540 drivechaind is ready')).toEqual({
      source: 'frontend',
      time: '00:15:18.540',
      message: 'drivechaind is ready',
    });
    expect(parseLogLine('2026-12-17T10:00:00Z UpdateTip: new best')).toEqual({
      source: '',
      time: '2026-12-17T10:00:00Z',
      message: 'UpdateTip: new best',
    });
    expect(parseLogLine('plain line')).toEqual({ source: '', time: '', message: 'plain line' });
    const esc = String.fromCharCode(27);
    expect(parseLogLine(`${esc}[32m12:00:01${esc}[0m ${esc}[33mwarn${esc}[0m`).message).toBe(`${esc}[33mwarn${esc}[0m`);
    expect(parseLogLine(`${esc}[31m[x] 12:00:01 bad`).message).toBe(`${esc}[31mbad`);
  });

  it('formats a log time as the Flutter log does', () => {
    const now = new Date(2026, 11, 17, 12, 0);
    expect(logTime(new Date(2026, 11, 17, 9, 5), now)).toBe('Today 09:05');
    expect(logTime(new Date(2026, 11, 16, 23, 59), now)).toBe('Yesterday 23:59');
    expect(logTime(new Date(2026, 9, 31, 21, 37), now)).toBe('Oct 31 21:37');
    expect(logTime(new Date(2025, 9, 31, 21, 37), now)).toBe('Oct 31 2025 21:37');
  });

  it('strips the leading daemon timestamp', () => {
    expect(stripLogTimestamp('2026-12-17T10:00:00.123Z  INFO started')).toBe('INFO started');
    expect(stripLogTimestamp('no time')).toBe('no time');
  });

  it('splits ANSI colors into spans', () => {
    const esc = String.fromCharCode(27);
    expect(parseAnsi(`flutter: a${esc}[1;31mred${esc}[0m b`)).toEqual([
      { text: 'a', color: null, bold: false },
      { text: 'red', color: 'red', bold: true },
      { text: ' b', color: null, bold: false },
    ]);
  });

  it('drops spam and keeps at most the cap of lines', () => {
    expect(isSpam('x tower_http::trace::on_response y')).toBe(true);
    expect(isSpam('initial_sync:sync_to_tip:sync_blocks #1234 x')).toBe(true);
    expect(isSpam('initial_sync:sync_to_tip:sync_blocks #2000 x')).toBe(false);
    expect(isSpam('UpdateTip')).toBe(false);
    expect(addFileLines(['a'], ['  b ', '', 'rpc: fetch completed in 1ms'], false)).toEqual(['a', 'b']);
    expect(addFileLines(['a'], ['c'], true)).toEqual(['c']);
    const many = Array.from({ length: maxLogLines + 5 }, (_, i) => `l${i}`);
    const kept = addFileLines([], many, false);
    expect(kept).toHaveLength(maxLogLines);
    expect(kept[0]).toBe('l5');
  });

  it('merges process lines in time order', () => {
    const line = (key: string, s: number) => ({ key, timestamp: new Date(s * 1000), message: key, stderr: false });
    expect(addProcessLines([line('a', 1), line('c', 3)], [line('b', 2)]).map((l) => l.key)).toEqual(['a', 'b', 'c']);
  });
});
