import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { createRef } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { Console } from '@/components/modern/console';
import type { Completion, ConsoleEntry, ConsoleService } from '@/lib/console';

afterEach(cleanup);

const service: ConsoleService = { name: 'bitcoin-cli', commands: [], execute: async () => '' };
const commands: Completion[] = [
  { command: 'getblockcount', service },
  { command: 'getblockchaininfo', service },
];

function renderConsole(props: Partial<Parameters<typeof Console>[0]> = {}) {
  const handlers = { onCommand: vi.fn(), onChange: vi.fn(), onKeyDown: vi.fn(), onRun: vi.fn() };
  render(
    <Console
      entries={[]}
      commands={commands}
      suggestions={[]}
      showServices={false}
      service="bitcoin-cli"
      value=""
      field={createRef()}
      {...handlers}
      {...props}
    />,
  );
  return handlers;
}

describe('Console', () => {
  it('lists the commands before the first result', () => {
    const { onCommand } = renderConsole();
    const output = screen.getByRole('log', { name: 'Console output' });
    expect(within(output).getByRole('heading', { name: 'Commands' })).toBeTruthy();
    fireEvent.click(within(output).getByRole('button', { name: 'getblockchaininfo' }));
    expect(onCommand).toHaveBeenCalledWith(commands[1]);
    expect((screen.getByRole('textbox', { name: 'Command' }) as HTMLInputElement).placeholder).toBe('bitcoin-cli');
  });

  it('shows the commands and their results, and a spinner while a command runs', () => {
    const at = new Date(2026, 11, 28, 9, 5, 7);
    const entries: ConsoleEntry[] = [
      { id: 0, timestamp: at, content: 'getblockcount', type: 'command', requestId: 'a' },
      { id: 1, timestamp: at, content: '120', type: 'response', requestId: 'a' },
      { id: 2, timestamp: at, content: 'bad', type: 'command', requestId: 'b' },
    ];
    renderConsole({ entries });
    const output = screen.getByRole('log', { name: 'Console output' });
    expect(within(output).queryByRole('heading')).toBeNull();
    expect(within(output).getByText('120')).toBeTruthy();
    expect(within(output).getAllByText('09:05:07')).toHaveLength(2);
    expect(within(output).getAllByRole('status')).toHaveLength(1);
  });

  it('marks the first suggestion for the Tab key and runs the input', () => {
    const { onRun, onKeyDown } = renderConsole({ suggestions: commands, value: 'getb', showServices: true });
    const list = screen.getByRole('listbox', { name: 'Command suggestions' });
    expect(within(list).getAllByRole('option').map((o) => o.textContent)).toEqual([
      'getblockcountbitcoin-clitab',
      'getblockchaininfobitcoin-cli',
    ]);
    fireEvent.keyDown(screen.getByRole('textbox', { name: 'Command' }), { key: 'Tab' });
    expect(onKeyDown).toHaveBeenCalledOnce();
    fireEvent.click(screen.getByRole('button', { name: 'Run' }));
    expect(onRun).toHaveBeenCalledOnce();
  });
});
