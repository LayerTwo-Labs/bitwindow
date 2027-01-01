import {
  type ConnectRequest,
  type ConnectResult,
  channel,
  errorCode,
  parseSiteMessage,
  SiteError,
  siteOrigin,
  type WalletMessage,
} from '@/lib/connect/protocol';

/** The wallet side of the popup: it takes the site origin from the first hello and answers one request at a time. */
export class ConnectHost {
  private site: string | undefined;
  private open: string | undefined;
  private stopped = false;
  private readonly listeners = new Set<() => void>();

  constructor(
    private readonly win: Window,
    private readonly handle: (origin: string, request: ConnectRequest) => Promise<ConnectResult>,
  ) {}

  /** The site origin, once the site said hello. */
  origin = (): string | undefined => this.site;

  subscribe = (listener: () => void): (() => void) => {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  };

  /** Tells the opener that the popup is ready, then listens. */
  start(): void {
    this.win.addEventListener('message', this.onMessage);
    this.win.opener?.postMessage({ channel, type: 'ready' } satisfies WalletMessage, '*');
  }

  /** Answers an open request with 4900 and stops listening. */
  stop(): void {
    this.stopped = true;
    this.win.removeEventListener('message', this.onMessage);
    if (this.open !== undefined) {
      this.reply({ channel, type: 'response', id: this.open, error: { code: errorCode.disconnected, message: 'the popup is closing' } });
      this.open = undefined;
    }
  }

  /** Sends an event to the site. */
  emit(message: Extract<WalletMessage, { type: 'event' }>): void {
    this.reply(message);
  }

  private reply(message: WalletMessage): void {
    if (this.site !== undefined) {
      this.win.opener?.postMessage(message, this.site);
    }
  }

  private readonly onMessage = (event: MessageEvent): void => {
    const opener = this.win.opener;
    if (this.stopped || opener === null || event.source !== opener) {
      return;
    }
    if (this.site !== undefined && event.origin !== this.site) {
      return;
    }
    const message = parseSiteMessage(event.data);
    if (message === undefined) {
      return;
    }
    if (this.site === undefined) {
      const origin = message.kind === 'hello' ? siteOrigin(event.origin) : undefined;
      if (origin !== undefined) {
        this.site = origin;
        for (const listener of this.listeners) {
          listener();
        }
      }
      return;
    }
    if (message.kind === 'hello') {
      return;
    }
    if (this.open !== undefined) {
      this.fail(message.id, new SiteError(errorCode.requestOpen, 'a request is already open'));
      return;
    }
    if (message.kind === 'badRequest') {
      this.fail(message.id, message.error);
      return;
    }
    void this.run(this.site, message.id, message.request);
  };

  private async run(origin: string, id: string, request: ConnectRequest): Promise<void> {
    this.open = id;
    let answer: WalletMessage;
    try {
      answer = { channel, type: 'response', id, result: await this.handle(origin, request) };
    } catch (err) {
      const error = err instanceof SiteError ? err : new SiteError(errorCode.internal, 'the wallet could not do the request');
      answer = { channel, type: 'response', id, error: { code: error.code, message: error.message } };
    }
    if (this.open !== id) {
      return;
    }
    this.open = undefined;
    this.reply(answer);
  }

  private fail(id: string, error: SiteError): void {
    this.reply({ channel, type: 'response', id, error: { code: error.code, message: error.message } });
  }
}
