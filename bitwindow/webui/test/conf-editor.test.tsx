import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ConfEditorPage } from '@/components/conf-editor';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { EnforcerConfService } from '@/gen/orchestrator/v1/enforcer_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { SidechainConfService } from '@/gen/orchestrator/v1/sidechain_conf_pb';
import { RpcProvider } from '@/lib/rpc';

let file = 'bitcoin';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/settings/conf',
  useSearchParams: () => new URLSearchParams({ file }),
}));

afterEach(() => {
  cleanup();
});

function fakeDaemons() {
  const fake = {
    bitcoin: 'chain=regtest\nserver=1\n[regtest]\nrpcport=18443\n',
    enforcer: '# bitwindow-enforcer-conf-version=1\nenable-mempool=true\n',
    thunder: '# Thunder\nheadless=true\nlog-level=DEBUG\nrpc-addr=127.0.0.1:6009\n',
    writes: [] as { file: string; content: string }[],
    reads: 0,
    restarts: 0,
  };
  const transport = createRouterTransport(({ service }) => {
    service(BitcoinConfService, {
      getBitcoinConfig: () => {
        fake.reads++;
        return { network: 'regtest', configContent: fake.bitcoin, configPath: '/x/bitwindow-bitcoin.conf', esploraUrl: '' };
      },
      writeBitcoinConfig: (req) => {
        fake.writes.push({ file: 'bitcoin', content: req.configContent });
        fake.bitcoin = req.configContent;
        return {};
      },
    });
    service(EnforcerConfService, {
      getEnforcerConfig: () => {
        return { configContent: fake.enforcer, cliArgs: ['--enable-mempool', '--node-rpc-pass=hunter2'] };
      },
      writeEnforcerConfig: (req) => {
        fake.writes.push({ file: 'enforcer', content: req.configContent });
        fake.enforcer = req.configContent;
        return {};
      },
    });
    service(SidechainConfService, {
      getSidechainConfig: (req) => {
        return {
          configContent: fake.thunder,
          defaultConfig: 'headless=true\nlog-level=DEBUG\nrpc-addr=127.0.0.1:6009\nnet-addr=127.0.0.1:4009\nmainchain-grpc-url=http://localhost:50051\n',
          cliArgs: ['--net-addr=127.0.0.1:4009'],
          network: 'regtest',
          configPath: `/x/${req.sidechainName}.conf`,
        };
      },
      writeSidechainConfig: (req) => {
        fake.writes.push({ file: req.sidechainName, content: req.configContent });
        fake.thunder = req.configContent;
        return {};
      },
    });
    service(OrchestratorService, {
      restartL1: () => {
        fake.restarts += 1;
        return {};
      },
    });
  });
  return { transport, fake };
}

async function loaded() {
  await screen.findByText('Saved');
}

function renderPage(name: string) {
  file = name;
  const { transport, fake } = fakeDaemons();
  render(
    <RpcProvider transport={transport} bitwindowdTransport={transport}>
      <ConfEditorPage />
    </RpcProvider>,
  );
  return fake;
}

describe('bitcoin.conf editor', () => {
  it('reads the file when the page opens', async () => {
    const fake = renderPage('bitcoin');
    await loaded();
    const text = screen.getByLabelText('Configuration') as HTMLTextAreaElement;
    expect(text.value).toContain('chain=regtest');
    expect(text.value).toContain('[regtest]\nrpcport=18443');
    expect(fake.reads).toBe(1);
    expect(screen.getByText('Saved')).toBeTruthy();
  });

  it('saves a changed option and reads the file back', async () => {
    const fake = renderPage('bitcoin');
    await loaded();
    fireEvent.change(screen.getByLabelText('Max Mempool Size'), { target: { value: '50' } });
    expect(screen.getByText('Modified')).toBeTruthy();
    fireEvent.click(screen.getByRole('tab', { name: /Diff/ }));
    expect(within(screen.getByRole('region', { name: 'Diff' })).getByText('+ maxmempool=50')).toBeTruthy();
    fireEvent.click(screen.getByRole('tab', { name: /File/ }));
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(fake.writes).toHaveLength(1));
    expect(fake.writes[0].content).toContain('maxmempool=50\n');
    await waitFor(() => expect(screen.getByText('Saved')).toBeTruthy());
    expect(fake.reads).toBe(2);
  });

  it('writes a network key into the section of the network', async () => {
    const fake = renderPage('bitcoin');
    await loaded();
    fireEvent.change(screen.getByLabelText('RPC Port'), { target: { value: '18999' } });
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(fake.writes).toHaveLength(1));
    expect(fake.writes[0].content).toContain('[regtest]\nrpcport=18999\n');
  });

  it('refuses to save a value Bitcoin Core rejects', async () => {
    const fake = renderPage('bitcoin');
    await loaded();
    fireEvent.change(screen.getByLabelText('Configuration'), {
      target: { value: 'chain=regtest\nprune=100\n' },
    });
    expect(await screen.findAllByText('Prune Mode takes 0, 1, or 550 MiB or more')).toHaveLength(1);
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    fireEvent.click(screen.getByRole('button', { name: 'Apply' }));
    expect(await screen.findAllByText('Prune Mode takes 0, 1, or 550 MiB or more')).toHaveLength(2);
    expect(fake.writes).toHaveLength(0);
    expect(fake.restarts).toBe(0);
  });

  it('applies: saves, then restarts Bitcoin Core and the enforcer', async () => {
    const fake = renderPage('bitcoin');
    fireEvent.click(await screen.findByRole('switch', { name: 'Transaction Index' }));
    fireEvent.click(screen.getByRole('button', { name: 'Apply' }));
    expect(await screen.findByText('Apply Changes')).toBeTruthy();
    expect(fake.writes[0].content).toContain('txindex=1');
    expect(fake.restarts).toBe(0);
    fireEvent.click(screen.getByRole('button', { name: 'Restart Now' }));
    expect(await screen.findByText('Restart Complete')).toBeTruthy();
    expect(fake.restarts).toBe(1);
    fireEvent.click(screen.getByRole('button', { name: 'Continue' }));
    expect(await screen.findByLabelText('Configuration')).toBeTruthy();
  });

  it('loads a preset and keeps the network', async () => {
    renderPage('bitcoin');
    fireEvent.click(await screen.findByRole('button', { name: 'Preset' }));
    fireEvent.click(screen.getByRole('menuitem', { name: /storage/i }));
    const text = (screen.getByLabelText('Configuration') as HTMLTextAreaElement).value;
    expect(text).toContain('prune=550');
    expect(text).toContain('chain=regtest');
    fireEvent.click(screen.getByRole('button', { name: 'Reset' }));
    expect((screen.getByLabelText('Configuration') as HTMLTextAreaElement).value).not.toContain('prune');
  });
});

describe('conf editor options', () => {
  it('lists the common settings first, filters by the search and shows the help of an option', async () => {
    renderPage('bitcoin');
    const common = await screen.findByRole('list', { name: 'Common Settings' });
    expect(within(common).getByText('txindex')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Search' }));
    fireEvent.change(screen.getByPlaceholderText('Search config options'), { target: { value: 'mempool' } });
    expect(screen.getByLabelText('Max Mempool Size')).toBeTruthy();
    expect(screen.queryByText('txindex')).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Help for Max Mempool Size' }));
    const help = screen.getByRole('region', { name: 'Max Mempool Size' });
    expect(within(help).getByText('Keep the transaction memory pool below <n> megabytes (default: 300)')).toBeTruthy();
    expect(within(help).getByText('maxmempool')).toBeTruthy();
    fireEvent.change(screen.getByPlaceholderText('Search config options'), { target: { value: 'nothing-matches' } });
    expect(screen.getByText('No options match your search')).toBeTruthy();
  });

  it('shows a read error and reads again on retry', async () => {
    file = 'bitcoin';
    let fail = true;
    const transport = createRouterTransport(({ service }) => {
      service(BitcoinConfService, {
        getBitcoinConfig: () => {
          if (fail) {
            fail = false;
            throw new ConnectError('orchestrator is down', Code.Unavailable);
          }
          return { network: 'regtest', configContent: 'chain=regtest\n', configPath: '/x/b.conf', esploraUrl: '' };
        },
      });
    });
    render(
      <RpcProvider transport={transport} bitwindowdTransport={transport}>
        <ConfEditorPage />
      </RpcProvider>,
    );
    expect(await screen.findByText(/orchestrator is down/i)).toBeTruthy();
    expect(screen.getByText('No config loaded')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Retry' }));
    await loaded();
    expect((screen.getByLabelText('Configuration') as HTMLTextAreaElement).value).toContain('chain=regtest');
  });
});

describe('enforcer conf editor', () => {
  it('saves a toggle and hides the RPC password in the CLI preview', async () => {
    const fake = renderPage('enforcer');
    expect(await screen.findByText('bip300301-enforcer --enable-mempool --node-rpc-pass=****')).toBeTruthy();
    expect(screen.queryByText(/hunter2/)).toBeNull();
    expect(screen.queryByLabelText('RPC Password')).toBeNull();
    fireEvent.click(screen.getByRole('switch', { name: 'Enable Mempool' }));
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(fake.writes).toHaveLength(1));
    expect(fake.writes[0].content).toContain('# bitwindow-enforcer-conf-version=1');
    expect(fake.writes[0].content).toContain('enable-mempool=false');
  });
});

describe('sidechain conf editor', () => {
  it('edits an endpoint and resets to the default file', async () => {
    const fake = renderPage('thunder');
    expect(await screen.findByText(/^thunder Conf Configurator$/i)).toBeTruthy();
    expect(screen.getByText('regtest')).toBeTruthy();
    const net = screen.getByLabelText('P2P Address') as HTMLInputElement;
    expect(net.placeholder).toBe('127.0.0.1:4009');
    fireEvent.change(screen.getByLabelText('RPC Address'), { target: { value: '127.0.0.1:7000' } });
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(fake.writes).toHaveLength(1));
    expect(fake.writes[0]).toMatchObject({ file: 'thunder' });
    expect(fake.writes[0].content).toContain('rpc-addr=127.0.0.1:7000');
    expect(fake.writes[0].content).toMatch(/^# thunder Configuration - Generated by thunder App/i);
    fireEvent.click(screen.getByRole('button', { name: 'More actions' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Reset to Default' }));
    expect((screen.getByLabelText('Configuration') as HTMLTextAreaElement).value).toContain('mainchain-grpc-url=http://localhost:50051');
  });

  it('has no editor for ZSide', () => {
    renderPage('zside');
    expect(screen.getByText('zside has no configurator.')).toBeTruthy();
  });
});
