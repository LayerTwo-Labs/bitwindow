import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ConfEditorPage } from '@/components/conf-editor';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { EnforcerConfService } from '@/gen/orchestrator/v1/enforcer_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { SidechainConfService } from '@/gen/orchestrator/v1/sidechain_conf_pb';
import { RpcProvider } from '@/lib/rpc';

let file = 'bitcoin';

vi.mock('next/navigation', () => ({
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
    const text = (await screen.findByLabelText('Configuration')) as HTMLTextAreaElement;
    expect(text.value).toContain('chain=regtest');
    expect(text.value).toContain('[regtest]\nrpcport=18443');
    expect(fake.reads).toBe(1);
    expect(screen.getByText('• Saved')).toBeTruthy();
  });

  it('saves a changed option and reads the file back', async () => {
    const fake = renderPage('bitcoin');
    fireEvent.change(await screen.findByLabelText('Max Mempool Size'), { target: { value: '50' } });
    expect(screen.getByText('• Modified')).toBeTruthy();
    expect(within(screen.getByRole('region', { name: 'Diff' })).getByText('+ maxmempool=50')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(fake.writes).toHaveLength(1));
    expect(fake.writes[0].content).toContain('maxmempool=50\n');
    await waitFor(() => expect(screen.getByText('• Saved')).toBeTruthy());
    expect(fake.reads).toBe(2);
  });

  it('writes a network key into the section of the network', async () => {
    const fake = renderPage('bitcoin');
    fireEvent.change(await screen.findByLabelText('RPC Port'), { target: { value: '18999' } });
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(fake.writes).toHaveLength(1));
    expect(fake.writes[0].content).toContain('[regtest]\nrpcport=18999\n');
  });

  it('refuses to save a value Bitcoin Core rejects', async () => {
    const fake = renderPage('bitcoin');
    fireEvent.change(await screen.findByLabelText('Configuration'), {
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
    fireEvent.click(await screen.findByRole('switch', { name: 'txindex' }));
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
    fireEvent.change(await screen.findByLabelText('Preset'), { target: { value: 'storage' } });
    const text = (screen.getByLabelText('Configuration') as HTMLTextAreaElement).value;
    expect(text).toContain('prune=550');
    expect(text).toContain('chain=regtest');
    fireEvent.click(screen.getByRole('button', { name: 'Reset' }));
    expect((screen.getByLabelText('Configuration') as HTMLTextAreaElement).value).not.toContain('prune');
  });
});

describe('enforcer conf editor', () => {
  it('saves a toggle and hides the RPC password in the CLI preview', async () => {
    const fake = renderPage('enforcer');
    expect(await screen.findByText('bip300301-enforcer --enable-mempool --node-rpc-pass=****')).toBeTruthy();
    expect(screen.queryByText(/hunter2/)).toBeNull();
    expect(screen.queryByLabelText('RPC Password')).toBeNull();
    fireEvent.click(screen.getByRole('switch', { name: 'enable-mempool' }));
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
    expect(net.value).toBe('127.0.0.1:4009');
    fireEvent.change(screen.getByLabelText('RPC Address'), { target: { value: '127.0.0.1:7000' } });
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(fake.writes).toHaveLength(1));
    expect(fake.writes[0]).toMatchObject({ file: 'thunder' });
    expect(fake.writes[0].content).toContain('rpc-addr=127.0.0.1:7000');
    expect(fake.writes[0].content).toMatch(/^# thunder Configuration - Generated by thunder App/i);
    fireEvent.click(screen.getByRole('button', { name: 'Reset to Default' }));
    expect((screen.getByLabelText('Configuration') as HTMLTextAreaElement).value).toContain('mainchain-grpc-url=http://localhost:50051');
  });

  it('has no editor for ZSide', () => {
    renderPage('zside');
    expect(screen.getByText('zside has no configurator.')).toBeTruthy();
  });
});
