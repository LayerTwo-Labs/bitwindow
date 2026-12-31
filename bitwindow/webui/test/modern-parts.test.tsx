import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { AmountField, Field, FieldRow, PasswordField, SavedRow, Select } from '@/components/modern/field';
import { ListCard, Panel, ToolPage } from '@/components/modern/page';
import {
  Address,
  Amount,
  addressChunks,
  BigValue,
  Button,
  ChoiceRow,
  PageHead,
  PillTabs,
  plainError,
  Row,
  SwitchRow,
  shortOutput,
  ValueRow,
} from '@/components/modern/parts';
import { Qr } from '@/components/modern/qr';
import { loadWalletCoreBeforeAll } from './wallet-core-wasm';

loadWalletCoreBeforeAll();

const back = vi.fn();
const push = vi.fn();
vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ back, push, replace: vi.fn() }),
}));

afterEach(() => {
  cleanup();
  back.mockReset();
  push.mockReset();
});

describe('modern helpers', () => {
  it('cleans an error', () => {
    expect(plainError('[unavailable] bitcoind is down')).toBe('Bitcoind is down');
    expect(plainError('list: Exception: no wallet')).toBe('List: no wallet');
    expect(plainError('')).toBe('');
  });

  it('cuts an address in groups of four and shortens an outpoint', () => {
    expect(addressChunks('bc1qxy2kgd')).toEqual(['bc1q', 'xy2k', 'gd']);
    expect(shortOutput(`${'a'.repeat(64)}:3`)).toBe('aaaa…aaaa:3');
    expect(shortOutput('short')).toBe('short');
  });
});

describe('modern rows', () => {
  it('runs a row tap and dims a row with no tap', () => {
    const tap = vi.fn();
    render(
      <>
        <Row icon="coins" title="Salary" subtitle="Today" trailing={<Amount value="1.0000,0000" detail="ECX" />} chevron onClick={tap} />
        <Row title="Locked" onClick={null} />
      </>,
    );
    fireEvent.click(screen.getByRole('button', { name: /Salary/ }));
    expect(tap).toHaveBeenCalledOnce();
    expect(screen.getByText('Locked').closest('div.opacity-45')).toBeTruthy();
    expect(screen.queryByRole('button', { name: /Locked/ })).toBeNull();
  });

  it('puts the subtitle on the line of the amount detail, not under the value', () => {
    render(
      <>
        <Row icon="coins" title="Salary" subtitle="Today" trailing={<Amount value="1.0000,0000" detail="ECX" />} chevron onClick={null} />
        <Row icon="coins" title="Rent" trailing={<Amount value="2.0000,0000" detail="ECX" />} onClick={null} />
      </>,
    );
    expect(screen.getByText('Today').parentElement?.parentElement).toBe(screen.getByText('ECX', { selector: '.shrink-0' }).parentElement);
    expect(screen.getByText('Salary').parentElement?.parentElement).toBe(screen.getByText('1.0000,0000').parentElement);
    expect(screen.getByText('2.0000,0000').parentElement?.parentElement).not.toBe(screen.getByText('Rent').parentElement);
  });

  it('marks the selected choice and the state of a switch', () => {
    const change = vi.fn();
    render(
      <>
        <ChoiceRow title="Fast" selected onClick={() => {}} />
        <SwitchRow title="Auto" value={false} onChange={change} />
      </>,
    );
    expect(screen.getByRole('option').getAttribute('aria-selected')).toBe('true');
    fireEvent.click(within(screen.getByRole('switch', { name: 'Auto' })).getByRole('button'));
    expect(change).toHaveBeenCalledWith(true);
  });

  it('shows a value row and a big value', () => {
    const copy = vi.fn();
    render(
      <>
        <BigValue value="1 ECX" detail="Spendable" />
        <ValueRow label="Output" value="77d0…a9e4:1" onClick={copy} />
        <Address address="bc1qxy2k" />
      </>,
    );
    fireEvent.click(screen.getByRole('button', { name: /Output/ }));
    expect(copy).toHaveBeenCalledOnce();
    expect(screen.getByText('Spendable')).toBeTruthy();
    expect(screen.getByText('bc1qxy2k').className).toContain('sr-only');
  });

  it('dims a button with no tap and shows a spinner while it loads', () => {
    render(
      <>
        <Button label="Send" onClick={null} />
        <Button label="Sign" onClick={() => {}} loading loadingLabel="Signing" />
      </>,
    );
    expect((screen.getByRole('button', { name: 'Send' }) as HTMLButtonElement).disabled).toBe(true);
    expect(screen.getByText('Signing')).toBeTruthy();
    expect(screen.getByRole('status', { name: 'Loading' })).toBeTruthy();
  });
});

describe('modern fields', () => {
  it('focuses the field and selects its text', () => {
    render(<Field label="Name" value="Regtest Wallet" onChange={() => {}} autoFocus="select" />);
    const input = screen.getByLabelText('Name') as HTMLInputElement;
    expect(document.activeElement).toBe(input);
    expect([input.selectionStart, input.selectionEnd]).toEqual([0, 14]);
  });

  it('edits a field and a select', () => {
    function Form() {
      const [text, setText] = useState('');
      const [pick, setPick] = useState<'a' | 'b'>('a');
      return (
        <>
          <Field label="Name" value={text} onChange={setText} error={text === 'x' ? 'bad name' : null} />
          <Select
            label="Kind"
            options={[
              { value: 'a', label: 'Alpha' },
              { value: 'b', label: 'Beta' },
            ]}
            selected={pick}
            onChange={setPick}
          />
        </>
      );
    }
    render(<Form />);
    fireEvent.change(screen.getByLabelText('Name'), { target: { value: 'x' } });
    expect(screen.getByRole('alert').textContent).toBe('Bad name');
    fireEvent.click(screen.getByRole('button', { name: 'Kind' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Beta' }));
    expect(screen.getByRole('button', { name: 'Kind' }).textContent).toContain('Beta');
  });

  it('keeps a password out of the attributes and shows it on request', () => {
    render(<PasswordField label="Password" value="hunter2" onChange={() => {}} autoComplete="off" />);
    const input = screen.getByLabelText('Password') as HTMLInputElement;
    expect(input.value).toBe('hunter2');
    expect(input.getAttribute('value')).toBeNull();
    expect(input.type).toBe('password');
    fireEvent.click(screen.getByRole('button', { name: 'Show password' }));
    expect(input.type).toBe('text');
  });

  it('pastes into a field row, and clears it', async () => {
    const readText = vi.fn().mockResolvedValue(' bc1q ');
    Object.defineProperty(navigator, 'clipboard', { value: { readText }, configurable: true });
    function Form() {
      const [text, setText] = useState('');
      return <FieldRow icon="wallet" label="To" placeholder="Address" value={text} onChange={setText} />;
    }
    render(<Form />);
    fireEvent.click(screen.getByRole('button', { name: 'Paste' }));
    await waitFor(() => expect((screen.getByLabelText('To') as HTMLInputElement).value).toBe('bc1q'));
    fireEvent.click(screen.getByRole('button', { name: 'Clear' }));
    expect((screen.getByLabelText('To') as HTMLInputElement).value).toBe('');
  });

  it('saves a label and shows the error of a failed save', async () => {
    const save = vi.fn().mockRejectedValueOnce(new Error('wallet is locked')).mockResolvedValue(undefined);
    render(<SavedRow label="Label" value="old" onSave={save} />);
    expect(screen.queryByRole('button', { name: 'Save' })).toBeNull();
    fireEvent.change(screen.getByLabelText('Label'), { target: { value: 'new ' } });
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    expect(await screen.findByText('Wallet is locked')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(save).toHaveBeenCalledTimes(2));
    expect(save).toHaveBeenLastCalledWith('new');
  });

  it('fills the amount with Max', () => {
    function Form() {
      const [amount, setAmount] = useState('');
      return <AmountField value={amount} onChange={setAmount} unit="ECX" onMax={() => setAmount('1.5')} />;
    }
    render(<Form />);
    fireEvent.change(screen.getByLabelText('Amount'), { target: { value: '0,25' } });
    expect((screen.getByLabelText('Amount') as HTMLInputElement).value).toBe('0.25');
    fireEvent.click(screen.getByRole('button', { name: 'Max' }));
    expect((screen.getByLabelText('Amount') as HTMLInputElement).value).toBe('1.5');
  });
});

describe('modern page', () => {
  it('goes back, searches, filters and shows the panel', () => {
    const select = vi.fn();
    function Page() {
      const [query, setQuery] = useState('');
      const [open, setOpen] = useState(true);
      return (
        <ToolPage
          title="UTXOs"
          search={{ query, onQuery: setQuery, placeholder: 'Search coins' }}
          filter={[{ label: 'Hide Frozen', onSelect: select }]}
          pills={[{ label: 'No Frozen', onClear: select }]}
          panel={open ? <Panel title="Salary" onClose={() => setOpen(false)} footer={<Button label="Send" onClick={() => {}} />} /> : undefined}
        >
          <div>query: {query}</div>
        </ToolPage>
      );
    }
    render(<Page />);
    fireEvent.click(screen.getByRole('button', { name: 'Back' }));
    expect(back.mock.calls.length + push.mock.calls.length).toBe(1);

    fireEvent.click(screen.getByRole('button', { name: 'Search' }));
    fireEvent.change(screen.getByPlaceholderText('Search coins'), { target: { value: 'abc' } });
    expect(screen.getByText('query: abc')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Search' }));
    expect(screen.getByText('query:')).toBeTruthy();

    fireEvent.click(screen.getByRole('button', { name: 'Filter' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Hide Frozen' }));
    fireEvent.click(screen.getByRole('button', { name: 'Clear No Frozen' }));
    expect(select).toHaveBeenCalledTimes(2);

    const panel = screen.getByRole('region', { name: 'Salary' });
    expect(within(panel).getByRole('button', { name: 'Send' })).toBeTruthy();
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(screen.queryByRole('region', { name: 'Salary' })).toBeNull();
  });

  it('holds a busy panel open', () => {
    const close = vi.fn();
    render(<Panel title="Signing" onClose={close} busy />);
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(close).not.toHaveBeenCalled();
    expect((screen.getByRole('button', { name: 'Close' }) as HTMLButtonElement).disabled).toBe(true);
  });

  it('shows the error, the skeleton, the empty line or the rows of a list card', () => {
    const { rerender } = render(<ListCard title="Coins" empty="No coins" loading="Loading coins">{[]}</ListCard>);
    expect(screen.getByRole('status', { name: 'Loading coins' })).toBeTruthy();
    rerender(<ListCard title="Coins" empty="No coins">{[]}</ListCard>);
    expect(screen.getByText('No coins')).toBeTruthy();
    rerender(<ListCard title="Coins" empty="No coins" error="[unavailable] down">{[]}</ListCard>);
    expect(screen.getByRole('alert').textContent).toBe('Down');
    expect(screen.queryByText('No coins')).toBeNull();
    rerender(
      <ListCard title="Coins" empty="No coins">
        {[<Row key="a" title="A" onClick={() => {}} />, <Row key="b" title="B" onClick={() => {}} />]}
      </ListCard>,
    );
    expect(within(screen.getByRole('list', { name: 'Coins' })).getAllByRole('listitem')).toHaveLength(2);
  });

  it('draws a QR code on a white field, or the error', async () => {
    const writeText = vi.fn(() => Promise.resolve());
    Object.defineProperty(window, 'isSecureContext', { value: true, configurable: true });
    Object.defineProperty(navigator, 'clipboard', { value: { writeText }, configurable: true });
    const { rerender } = render(<Qr data="bitcoin:bc1q" address="bc1qxy2k" />);
    const svg = screen.getByRole('img', { name: 'QR code' });
    expect(svg.getAttribute('viewBox')).toBe('0 0 21 21');
    expect(svg.querySelector('path')?.getAttribute('d')).toMatch(/^M0 0h1v1h-1zM1 0h1v1h-1z/);
    fireEvent.click(screen.getByRole('button', { name: 'Copy address' }));
    await waitFor(() => expect(writeText).toHaveBeenCalledWith('bc1qxy2k'));
    expect(screen.getByRole('button', { name: 'Copied' })).toBeTruthy();
    rerender(<Qr data={null} error="no address" />);
    expect(screen.getByText('No address')).toBeTruthy();
  });
});

describe('PillTabs', () => {
  it('names each tab by its label one time', () => {
    const onChange = vi.fn();
    const tabs = [
      { id: 'send', label: 'Send' },
      { id: 'receive', label: 'Receive' },
    ] as const;
    render(<PillTabs tabs={tabs} selected="send" onChange={onChange} />);
    expect(screen.getByRole('tab', { name: 'Send' }).getAttribute('aria-selected')).toBe('true');
    fireEvent.click(screen.getByRole('tab', { name: 'Receive' }));
    expect(onChange).toHaveBeenCalledWith('receive');
  });
});

describe('PageHead', () => {
  it('wraps a title of more lines at full size', () => {
    render(<PageHead title="Will the coin close above 200,000 in 2027?" titleLines={3} />);
    const head = screen.getByRole('heading', { name: /Will the coin close/ });
    expect(head.className).toContain('line-clamp-3');
    expect(head.className).toContain('text-[28px]');
  });

  it('shrinks a title of one line to fit', () => {
    render(<PageHead title="Markets" />);
    expect(screen.getByRole('heading', { name: 'Markets' }).className).not.toContain('line-clamp');
  });
});
