import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { copiedMs } from '@/components/modern/copy';
import { PasskeyLanding, SessionFailed } from '@/components/passkey-landing';
import { PasskeyNoAccount, PasskeyUnavailable } from '@/lib/wallet';

const session = vi.hoisted(() => ({
  usedPasskeyBefore: false,
  start: vi.fn(async () => {}),
  prepareAccount: vi.fn(),
  getStarted: vi.fn(async () => {}),
  signInWithExistingPasskey: vi.fn(async () => 'noPasskeyFound'),
  signInFromOtherDevice: vi.fn(async () => {}),
  createPasskey: vi.fn(async () => {}),
}));

vi.mock('@/lib/rpc', async (original) => ({
  ...(await original<typeof import('@/lib/rpc')>()),
  usePublicSession: () => session,
}));

const labels = () => screen.getAllByRole('button').map((b) => b.textContent);
const click = (name: string) => fireEvent.click(screen.getByRole('button', { name }));
const enabled = (name: string) =>
  waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name }).disabled).toBe(false));
const inAppBrowser = async () => {
  await screen.findByRole('heading', { name: 'Open in Your Browser' });
  expect(screen.getByText('This in-app browser does not support passkeys. Copy this link and open it in your default browser.')).toBeTruthy();
  expect(labels()).toEqual(['Copy Link', 'Try Again']);
  await enabled('Try Again');
};

describe('PasskeyLanding', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    session.usedPasskeyBefore = false;
  });
  afterEach(cleanup);

  it('starts a new user with no sign-in', async () => {
    render(<PasskeyLanding />);
    expect(labels()).toEqual(['Get Started', 'Sign In']);
    click('Get Started');
    await waitFor(() => expect(session.getStarted).toHaveBeenCalledOnce());
    expect(session.signInWithExistingPasskey).not.toHaveBeenCalled();
  });

  it('puts Sign In first in a browser that used a passkey before', () => {
    session.usedPasskeyBefore = true;
    render(<PasskeyLanding />);
    expect(labels()).toEqual(['Sign In', 'Get Started']);
  });

  it('offers a new passkey, a new try and another device after a sign-in with no passkey', async () => {
    render(<PasskeyLanding />);
    click('Sign In');
    await screen.findByRole('heading', { name: 'No Passkey Used' });
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Try Again' }).disabled).toBe(false));
    expect(labels()).toEqual(['Create a Passkey', 'Try Again', 'Use a Passkey from Another Device']);
    click('Use a Passkey from Another Device');
    await waitFor(() => expect(session.signInFromOtherDevice).toHaveBeenCalledOnce());
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Create a Passkey' }).disabled).toBe(false));
    click('Create a Passkey');
    await waitFor(() => expect(session.createPasskey).toHaveBeenCalledOnce());
  });

  it.each([
    ['Get Started', 'getStarted'],
    ['Sign In', 'signInWithExistingPasskey'],
  ] as const)('shows No Account for This Passkey when %s picks a passkey with no account', async (label, method) => {
    session[method].mockRejectedValueOnce(new PasskeyNoAccount());
    render(<PasskeyLanding />);
    click(label);
    await screen.findByRole('heading', { name: 'No Account for This Passkey' });
    expect(
      screen.getByText(
        'This passkey has no BitWindow account, which happens if setup did not finish. Sign in with another passkey or create a new one.',
      ),
    ).toBeTruthy();
    expect(labels()).toEqual(['Create a New Passkey', 'Sign In with Another Passkey', 'Use a Passkey from Another Device']);
    await waitFor(() => expect(session.prepareAccount).toHaveBeenLastCalledWith(true));
    await enabled('Create a New Passkey');
    click('Create a New Passkey');
    await waitFor(() => expect(session.createPasskey).toHaveBeenCalledOnce());
  });

  it('asks the password manager to remove the passkey only when the user presses Remove This Passkey', async () => {
    const remove = vi.fn(async () => {});
    session.signInWithExistingPasskey.mockRejectedValueOnce(new PasskeyNoAccount(remove));
    render(<PasskeyLanding />);
    click('Sign In');
    await screen.findByRole('heading', { name: 'No Account for This Passkey' });
    expect(labels()).toEqual([
      'Create a New Passkey',
      'Sign In with Another Passkey',
      'Use a Passkey from Another Device',
      'Remove This Passkey',
    ]);
    expect(remove).not.toHaveBeenCalled();
    await enabled('Remove This Passkey');
    click('Remove This Passkey');
    await screen.findByText('Asked your password manager to remove this passkey. It may take a moment to disappear.');
    expect(remove).toHaveBeenCalledOnce();
    expect(labels()).toEqual(['Create a New Passkey', 'Sign In with Another Passkey', 'Use a Passkey from Another Device']);
  });

  it('shows the error when the password manager refuses the removal', async () => {
    const remove = vi.fn(async () => {
      throw new Error('the password manager refused');
    });
    session.signInWithExistingPasskey.mockRejectedValueOnce(new PasskeyNoAccount(remove));
    render(<PasskeyLanding />);
    click('Sign In');
    await enabled('Remove This Passkey');
    click('Remove This Passkey');
    await screen.findByText('The password manager refused');
    expect(screen.getByRole('button', { name: 'Remove This Passkey' })).toBeTruthy();
  });

  it('leaves No Account for This Passkey for a sign-in with another passkey', async () => {
    session.signInWithExistingPasskey.mockRejectedValueOnce(new PasskeyNoAccount());
    session.signInWithExistingPasskey.mockResolvedValueOnce('signedIn');
    render(<PasskeyLanding />);
    click('Sign In');
    await screen.findByRole('heading', { name: 'No Account for This Passkey' });
    await enabled('Sign In with Another Passkey');
    click('Sign In with Another Passkey');
    await screen.findByRole('heading', { name: 'Welcome to BitWindow' });
    expect(session.signInWithExistingPasskey).toHaveBeenCalledTimes(2);
  });

  it.each([
    ['Get Started', 'getStarted'],
    ['Sign In', 'signInWithExistingPasskey'],
  ] as const)('shows Open in Your Browser when %s gets no prompt, and Try Again runs it again', async (label, method) => {
    session[method].mockRejectedValueOnce(new PasskeyUnavailable());
    render(<PasskeyLanding />);
    click(label);
    await inAppBrowser();
    click('Try Again');
    await waitFor(() => expect(session[method]).toHaveBeenCalledTimes(2));
  });

  it.each([
    ['Create a Passkey', 'createPasskey'],
    ['Try Again', 'signInWithExistingPasskey'],
    ['Use a Passkey from Another Device', 'signInFromOtherDevice'],
  ] as const)('shows Open in Your Browser when %s after no passkey gets no prompt', async (label, method) => {
    render(<PasskeyLanding />);
    click('Sign In');
    await screen.findByRole('heading', { name: 'No Passkey Used' });
    await enabled(label);
    session[method].mockRejectedValueOnce(new PasskeyUnavailable());
    click(label);
    await inAppBrowser();
    const before = session[method].mock.calls.length;
    click('Try Again');
    await waitFor(() => expect(session[method]).toHaveBeenCalledTimes(before + 1));
  });

  it('leaves Open in Your Browser for the error of a new try', async () => {
    session.getStarted.mockRejectedValueOnce(new PasskeyUnavailable()).mockRejectedValueOnce(new Error('the server is down'));
    render(<PasskeyLanding />);
    click('Get Started');
    await inAppBrowser();
    click('Try Again');
    expect(await screen.findByText(/the server is down/i)).toBeTruthy();
    expect(screen.getByRole('heading', { name: 'Welcome to BitWindow' })).toBeTruthy();
  });

  it('shows the error of a failed start', async () => {
    session.getStarted.mockRejectedValueOnce(new Error('the server is down'));
    render(<PasskeyLanding />);
    click('Get Started');
    expect(await screen.findByText(/the server is down/i)).toBeTruthy();
  });
});

describe('SessionFailed', () => {
  afterEach(cleanup);

  it('shows Open in Your Browser when the sign-in gets no prompt', async () => {
    vi.clearAllMocks();
    session.signInWithExistingPasskey.mockRejectedValueOnce(new PasskeyUnavailable());
    render(<SessionFailed error="The server got too many requests." />);
    click('Sign In');
    await inAppBrowser();
    expect(screen.queryByText('The server got too many requests.')).toBeNull();
    click('Try Again');
    await waitFor(() => expect(session.signInWithExistingPasskey).toHaveBeenCalledTimes(2));
  });

  it('offers a new try and a sign-in, and no new account', async () => {
    vi.clearAllMocks();
    render(<SessionFailed error="The server got too many requests." />);
    expect(screen.getByText('The server got too many requests.')).toBeTruthy();
    expect(labels()).toEqual(['Try Again', 'Sign In']);
    click('Try Again');
    await waitFor(() => expect(session.start).toHaveBeenCalledOnce());
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Sign In' }).disabled).toBe(false));
    click('Sign In');
    await waitFor(() => expect(session.signInWithExistingPasskey).toHaveBeenCalledOnce());
  });
});

describe('Open in Your Browser', () => {
  const writeText = vi.fn((_: string) => Promise.resolve());

  beforeEach(() => {
    vi.clearAllMocks();
    session.usedPasskeyBefore = false;
    Object.defineProperty(window, 'isSecureContext', { value: true, configurable: true });
    Object.defineProperty(navigator, 'clipboard', { value: { writeText }, configurable: true });
  });
  afterEach(() => {
    cleanup();
    vi.useRealTimers();
  });

  it('copies the page link and shows Link Copied for copiedMs', async () => {
    session.getStarted.mockRejectedValueOnce(new PasskeyUnavailable());
    render(<PasskeyLanding />);
    click('Get Started');
    await inAppBrowser();
    vi.useFakeTimers();
    await act(async () => click('Copy Link'));
    expect(writeText).toHaveBeenCalledWith(window.location.href);
    expect(labels()).toEqual(['Link Copied', 'Try Again']);
    act(() => vi.advanceTimersByTime(copiedMs - 1));
    expect(labels()).toEqual(['Link Copied', 'Try Again']);
    act(() => vi.advanceTimersByTime(1));
    expect(labels()).toEqual(['Copy Link', 'Try Again']);
  });

  it('shows the error of a refused copy', async () => {
    writeText.mockRejectedValueOnce(new Error('Write permission denied.'));
    session.getStarted.mockRejectedValueOnce(new PasskeyUnavailable());
    render(<PasskeyLanding />);
    click('Get Started');
    await inAppBrowser();
    click('Copy Link');
    expect(await screen.findByText(/Write permission denied/)).toBeTruthy();
    expect(labels()).toEqual(['Copy Link', 'Try Again']);
  });
});
