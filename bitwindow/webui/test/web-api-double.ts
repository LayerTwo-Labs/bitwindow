import { create, type MessageInitShape, toBinary } from '@bufbuild/protobuf';
import { timestampNow } from '@bufbuild/protobuf/wkt';
import {
  Code,
  ConnectError,
  createRouterTransport,
  type HandlerContext,
  type Interceptor,
  type Transport,
} from '@connectrpc/connect';
import { type DrivechainEvent, DrivechainService, type ListSidechainsResponse_Sidechain } from '@/gen/drivechain/v1/drivechain_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';
import { AuthService, type Session, SessionSchema } from '@/gen/web/v1/auth_pb';
import {
  type BitName,
  type BitNameRegistration,
  BitNameRegistrationState,
  BitNamesService,
  type Paymail,
  type ReadBitNameCommitmentResponseSchema,
} from '@/gen/web/v1/bitnames_pb';
import {
  type Address,
  Chain,
  ChainService,
  ChainStateSchema,
  type Utxo,
  WalletStateSchema,
  type WalletTransaction,
} from '@/gen/web/v1/chain_pb';
import { CoinshiftService, type Swap } from '@/gen/web/v1/coinshift_pb';
import { ChallengeService } from '@/gen/web/v1/challenge_pb';
import { FaucetService } from '@/gen/web/v1/faucet_pb';
import { PasskeyService, PasskeySchema } from '@/gen/web/v1/passkey_pb';
import {
  type UserData,
  UserDataSchema,
  type VaultKey,
  VaultKeySchema,
  VaultService,
  type Wallet,
  WalletSchema,
} from '@/gen/web/v1/vault_pb';
import { type WatchEvent, WatchEventSchema, WatchService } from '@/gen/web/v1/watch_pb';
import { fromBase64Url, toBase64Url, toHex } from '@/lib/wallet/bytes';
import { proofHeader } from '@/lib/wallet/account-pow';
import { solveAccountChallenge } from '@/lib/wallet/account-pow-search';
import {
  accountProof,
  createAccount,
  type NewWallet,
  noAccountMessage,
  stepUpHeader,
  type Vault,
  type VaultDeps,
} from '@/lib/wallet/vault';
import { accountPowCounter } from '@/lib/wallet-core';
import { noPromptMs, type Passkeys } from '@/lib/wallet/webauthn';

/** Makes an account with a new passkey and a solved account challenge. */
export async function newAccount(deps: VaultDeps, credentialName: string): Promise<Vault> {
  return createAccount(deps, credentialName, (await accountProof(deps, solveAccountChallenge)).proof);
}

/** Makes an account with a new passkey and one wallet. */
export async function accountWithWallet(deps: VaultDeps, credentialName: string, wallet: NewWallet): Promise<Vault> {
  const vault = await newAccount(deps, credentialName);
  await vault.createWallet(wallet);
  return vault;
}

const encoder = new TextEncoder();

interface FakeCredential {
  id: Uint8Array<ArrayBuffer>;
  secret: CryptoKey;
  userHandle: Uint8Array<ArrayBuffer>;
}

/** The user closes a prompt, slower than noPromptMs. */
const closePrompt = () => new Promise((resolve) => setTimeout(resolve, noPromptMs + 50));

/** A WebAuthn authenticator with PRF, for tests only. PRF = HMAC-SHA256(credential secret, eval input). */
export class FakeAuthenticator implements Passkeys {
  readonly credentials: FakeCredential[] = [];
  /** Every PRF output this authenticator gave. */
  readonly prfOutputs: Uint8Array[] = [];
  prompts = 0;
  prfAtCreate = true;
  /** The transports create gives. */
  transports: AuthenticatorTransport[] = ['internal'];
  prfSupported = true;
  /** The user closes the next prompt, slower than noPromptMs. */
  cancelNext = false;
  /** Refuses every call at once with no prompt, as an in-app browser does. */
  refuseAll = false;
  /** The next get throws this. */
  failNext: Error | null = null;
  /** How long the user takes to answer a prompt, in ms. */
  answerMs = 0;
  /** The credential a discoverable get picks. Default: the newest. */
  pick: Uint8Array | undefined;
  /** Refuses immediate mediation as an unknown enum value, as a browser that has it off does. */
  immediateOff = false;
  /** The options of every get, newest last. */
  readonly gets: CredentialRequestOptions[] = [];

  async create(options?: CredentialCreationOptions): Promise<Credential | null> {
    const publicKey = options?.publicKey;
    if (!publicKey) {
      throw new Error('no publicKey options');
    }
    this.refuseIfAsked();
    this.prompts++;
    await this.cancelIfAsked();
    const credential: FakeCredential = {
      id: crypto.getRandomValues(new Uint8Array(16)),
      secret: await crypto.subtle.generateKey({ name: 'HMAC', hash: 'SHA-256' }, false, ['sign']),
      userHandle: new Uint8Array(publicKey.user.id as ArrayBuffer),
    };
    this.credentials.push(credential);
    const evalFirst = publicKey.extensions?.prf?.eval?.first;
    const extensions: AuthenticationExtensionsClientOutputs = this.prfSupported
      ? {
          credProps: { rk: true },
          prf: {
            enabled: true,
            results: this.prfAtCreate && evalFirst ? { first: await this.prf(credential, evalFirst) } : undefined,
          },
        }
      : {};
    return this.credential(credential, {
      clientDataJSON: this.clientData('webauthn.create', publicKey.challenge),
      attestationObject: encoder.encode('attestation').buffer,
      getTransports: () => this.transports,
    }, extensions);
  }

  async get(options?: CredentialRequestOptions): Promise<Credential | null> {
    const publicKey = options?.publicKey;
    if (!publicKey) {
      throw new Error('no publicKey options');
    }
    this.gets.push(options);
    if (this.failNext) {
      const err = this.failNext;
      this.failNext = null;
      throw err;
    }
    this.refuseIfAsked();
    if (this.immediateOff && options.mediation === ('immediate' as CredentialMediationRequirement)) {
      throw new TypeError("The provided value 'immediate' is not a valid enum value of type CredentialMediationRequirement.");
    }
    if (options.mediation === ('immediate' as CredentialMediationRequirement) && this.credentials.length === 0) {
      throw new DOMException('no credential', 'NotAllowedError');
    }
    this.prompts++;
    await new Promise((resolve) => setTimeout(resolve, this.answerMs));
    await this.cancelIfAsked();
    const allowed = publicKey.allowCredentials?.map((d) => toHex(new Uint8Array(d.id as ArrayBuffer)));
    const want = this.pick ? toHex(this.pick) : undefined;
    const credential = [...this.credentials]
      .reverse()
      .find((c) => (allowed?.length ? allowed.includes(toHex(c.id)) : want === undefined || want === toHex(c.id)));
    if (!credential) {
      await closePrompt();
      throw new DOMException('no credential', 'NotAllowedError');
    }
    const evalFirst = publicKey.extensions?.prf?.eval?.first;
    const extensions: AuthenticationExtensionsClientOutputs =
      this.prfSupported && evalFirst ? { prf: { results: { first: await this.prf(credential, evalFirst) } } } : {};
    return this.credential(credential, {
      clientDataJSON: this.clientData('webauthn.get', publicKey.challenge),
      authenticatorData: new Uint8Array(37).buffer,
      signature: new Uint8Array(64).fill(1).buffer,
      userHandle: credential.userHandle.buffer,
    }, extensions);
  }

  private refuseIfAsked(): void {
    if (this.refuseAll) {
      throw new DOMException('refused', 'NotAllowedError');
    }
  }

  private async cancelIfAsked(): Promise<void> {
    if (this.cancelNext) {
      this.cancelNext = false;
      await closePrompt();
      throw new DOMException('closed', 'NotAllowedError');
    }
  }

  private async prf(credential: FakeCredential, input: BufferSource): Promise<ArrayBuffer> {
    const out = await crypto.subtle.sign('HMAC', credential.secret, input);
    this.prfOutputs.push(new Uint8Array(out.slice(0)));
    return out;
  }

  private clientData(type: string, challenge: BufferSource): ArrayBuffer {
    const bytes = new Uint8Array(challenge as ArrayBuffer);
    return encoder.encode(JSON.stringify({ type, challenge: toBase64Url(bytes), origin: 'https://localhost' })).buffer;
  }

  private credential(
    credential: FakeCredential,
    response: Record<string, unknown>,
    extensions: AuthenticationExtensionsClientOutputs,
  ): Credential {
    return {
      id: toBase64Url(credential.id),
      rawId: credential.id.slice().buffer,
      type: 'public-key',
      authenticatorAttachment: 'platform',
      response,
      getClientExtensionResults: () => extensions,
    } as unknown as Credential;
  }
}

interface Account {
  id: string;
  /** Credential names, by credential id hex. */
  passkeys: Map<string, string>;
  vaultKeys: Map<string, VaultKey>;
  wallets: Map<string, Wallet>;
  userData: Map<string, UserData>;
}

interface ServerSession {
  id: Uint8Array;
  idHash: Uint8Array;
  accountId: string;
  credentialId: Uint8Array;
  deviceWrappedViewKey: Uint8Array;
}

/** One browser: its cookie jar holds at most one session. */
export interface Browser {
  transport: Transport;
  session: ServerSession | undefined;
}

/** An in-memory web API, for tests only. It does not check WebAuthn signatures. */
export class WebApiDouble {
  readonly accounts = new Map<string, Account>();
  readonly sessions: ServerSession[] = [];
  /** The protobuf bytes of every request message, from every browser. */
  readonly requests: Uint8Array[] = [];
  /** The request headers of every call, from every browser. */
  readonly requestHeaders: Headers[] = [];
  /** The methods that took a step-up token, oldest first. */
  readonly steppedUp: string[] = [];
  /** Open step-up challenges, by base64url challenge. */
  private readonly stepUpChallenges = new Map<string, ServerSession>();
  /** Step-up tokens that are not used yet. */
  private readonly stepUpTokens = new Map<string, ServerSession>();
  /** The leading zero bits that an account challenge asks. */
  challengeBits = 0;
  /** The proof header of each BeginRegistration with no session. */
  readonly proofs: string[] = [];
  /** Account challenges that are not used yet, by token. */
  private readonly challenges = new Map<string, Uint8Array>();
  readonly broadcasts: { chain: Chain; raw: Uint8Array }[] = [];
  /** The node refusal text of the next broadcast, if set. */
  refuseBroadcast: string | undefined;
  readonly watchOpens: Address[][] = [];
  utxos: Utxo[] = [];
  /** Addresses with an output that is gone, as `chain:hex`. */
  readonly usedAddresses = new Set<string>();
  transactions: WalletTransaction[] = [];
  readonly rawTransactions = new Map<string, Uint8Array>();
  /** The node read forward's `ListSidechains`. */
  sidechains: ListSidechainsResponse_Sidechain[] = [];
  /** The node read forward's `ListDrivechainActivity`. */
  activity: DrivechainEvent[] = [];
  /** The Coinshift swaps of `ListSwaps`. */
  swaps: Swap[] = [];
  /** The txids, in internal byte order as hex, of each `GetPaymentProof`. */
  readonly proofReads: string[] = [];
  /** The raw L1 payment of each `GetPaymentProof`. */
  paymentTx: Uint8Array = new Uint8Array();
  /** The signed registrations of SubmitBitNameRegistration, by reservation txid hex. */
  readonly submittedRegistrations = new Map<string, Uint8Array>();
  /** The registration states of GetBitNameRegistrations, by reservation txid hex. */
  readonly registrations = new Map<string, BitNameRegistration>();
  /** The records of GetBitName, by name hash hex. */
  readonly bitnames = new Map<string, BitName>();
  readonly paymail: Paymail[] = [];
  /** ReadBitNameCommitment answers, by host:port. */
  readonly commitments = new Map<string, MessageInitShape<typeof ReadBitNameCommitmentResponseSchema>>();
  readonly paymailRequests: Uint8Array[][] = [];
  /** The tip height of each chain. */
  readonly tips = new Map<Chain, number>();
  /** The addresses of each faucet claim, oldest first. */
  readonly faucetClaims: string[] = [];
  private readonly watchers = new Set<(event: WatchEvent) => void>();
  /** The node read forward's Truthcoin answers. */
  readonly truthcoin = {
    blockCount: 100n,
    markets: new Map<string, string>(),
    slotStatusJson: '{"current_period":0}',
    periods: new Map<number, string>(),
    votesJson: '[]',
    votecoin: new Map<string, bigint>(),
    /** The node `get_transaction` result of each broadcast transaction, by txid hex. */
    transactions: new Map<string, string>(),
  };

  /** Sends an event to every open Watch stream. */
  push(event: WatchEvent): void {
    for (const watcher of this.watchers) {
      watcher(event);
    }
  }

  state(addresses: Address[]) {
    const keys = new Set(addresses.map((a) => `${a.chain}:${toHex(a.value)}`));
    const chains = [Chain.L1, Chain.THUNDER, Chain.TRUTHCOIN, Chain.COINSHIFT, Chain.BITNAMES].map((chain) => {
      const utxos = this.utxos.filter((u) => u.address?.chain === chain && keys.has(`${chain}:${toHex(u.address.value)}`));
      const used = addresses.filter(
        (a) =>
          a.chain === chain &&
          (this.usedAddresses.has(`${chain}:${toHex(a.value)}`) ||
            utxos.some((u) => u.address && toHex(u.address.value) === toHex(a.value))),
      );
      return create(ChainStateSchema, {
        chain,
        confirmedSats: utxos.filter((u) => u.height !== undefined).reduce((s, u) => s + u.valueSats, 0n),
        pendingSats: utxos.filter((u) => u.height === undefined).reduce((s, u) => s + u.valueSats, 0n),
        utxos,
        usedAddresses: used,
        tip: { height: this.tips.get(chain) ?? 100, hash: new Uint8Array(32).fill(chain) },
      });
    });
    return create(WalletStateSchema, { chains });
  }

  browser(): Browser {
    const browser: Browser = { session: undefined, transport: undefined as unknown as Transport };
    const capture: Interceptor = (next) => async (req) => {
      if (!req.stream) {
        this.requests.push(toBinary(req.method.input, req.message));
      }
      this.requestHeaders.push(new Headers(req.header));
      return next(req);
    };
    browser.transport = createRouterTransport(
      ({ service }) => {
        service(AuthService, this.auth(browser));
        service(PasskeyService, this.passkey(browser));
        service(ChallengeService, {
          getChallenge: () => {
            const token = toBase64Url(crypto.getRandomValues(new Uint8Array(16)));
            const nonce = crypto.getRandomValues(new Uint8Array(16));
            this.challenges.set(token, nonce);
            return {
              challenge: {
                token,
                nonce,
                difficultyBits: this.challengeBits,
                expiresAt: { seconds: BigInt(Math.floor(Date.now() / 1000) + 600) },
                argon2: this.argon2,
              },
            };
          },
        });
        service(VaultService, this.vault(browser));
        service(ChainService, this.chain(browser));
        service(WatchService, this.watch(browser));
        service(DrivechainService, {
          listSidechains: () => ({ sidechains: this.sidechains }),
          listDrivechainActivity: () => ({ events: this.activity }),
        });
        service(OrchestratorService, { getMainchainBlockchainInfo: () => ({ chain: 'signet', blocks: 100 }) });
        service(TruthcoinService, {
          getBlockCount: () => ({ count: this.truthcoin.blockCount }),
          marketGet: (req) => ({ marketJson: this.truthcoin.markets.get(req.marketId) ?? '' }),
          slotStatus: () => ({ statusJson: this.truthcoin.slotStatusJson }),
          votePeriod: (req) => ({ periodJson: this.truthcoin.periods.get(req.periodId ?? 0) ?? '' }),
          voteList: () => ({ votesJson: this.truthcoin.votesJson }),
          votecoinBalance: (req) => ({ votecoinUnits: this.truthcoin.votecoin.get(req.address) ?? 0n }),
          getTransaction: (req) => ({ transactionJson: this.truthcoin.transactions.get(req.txid) ?? 'null' }),
        });
        service(CoinshiftService, {
          listSwaps: () => ({
            swaps: this.swaps,
            coinshiftTip: { height: this.tips.get(Chain.COINSHIFT) ?? 100 },
            l1Tip: { height: this.tips.get(Chain.L1) ?? 100 },
          }),
          getPaymentProof: (req) => {
            this.proofReads.push(toHex(req.txid));
            return { merkleBlock: new Uint8Array([1, 2, 3]), rawTx: this.paymentTx };
          },
        });
        service(BitNamesService, {
          getBitName: (req) => ({
            bitname: this.bitnames.get(toHex(req.nameHash)),
            bitnamesTip: { height: this.tips.get(Chain.BITNAMES) ?? 100 },
            l1Tip: { height: this.tips.get(Chain.L1) ?? 100 },
          }),
          submitBitNameRegistration: (req) => {
            this.submittedRegistrations.set(toHex(req.reservationTxid), req.registrationTx);
            return {};
          },
          getBitNameRegistrations: (req) => ({
            registrations: req.reservationTxids.map(
              (t) => this.registrations.get(toHex(t)) ?? { reservationTxid: t, state: BitNameRegistrationState.UNKNOWN },
            ),
            bitnamesTip: { height: this.tips.get(Chain.BITNAMES) ?? 100 },
            l1Tip: { height: this.tips.get(Chain.L1) ?? 100 },
          }),
          listBitNamesPaymail: (req) => {
            this.paymailRequests.push(req.addresses);
            const wanted = new Set(req.addresses.map(toHex));
            return { paymail: this.paymail.filter((p) => wanted.has(toHex(p.address))), bitnamesTip: { height: this.tips.get(Chain.BITNAMES) ?? 100 } };
          },
          readBitNameCommitment: (req) => {
            const answer = this.commitments.get(req.address);
            if (answer === undefined) {
              throw new ConnectError('nothing serves bitname_commit there', Code.Unavailable);
            }
            return answer;
          },
        });
        service(FaucetService, {
          getFaucet: () => {
            this.account(browser);
            return { available: true, amountBtc: 3 };
          },
          claimCoins: (req) => {
            this.account(browser);
            this.faucetClaims.push(req.address);
            return { txid: 'ab'.repeat(32), amountBtc: 3 };
          },
        });
      },
      { transport: { interceptors: [capture] } },
    );
    return browser;
  }

  private account(browser: Browser): Account {
    const session = browser.session;
    if (!session || !this.sessions.includes(session)) {
      throw new ConnectError('no session', Code.Unauthenticated);
    }
    const account = this.accounts.get(session.accountId);
    if (!account) {
      throw new ConnectError('no account', Code.Unauthenticated);
    }
    return account;
  }

  private async startSession(browser: Browser, accountId: string, credentialId: Uint8Array): Promise<void> {
    const id = crypto.getRandomValues(new Uint8Array(32));
    const session: ServerSession = {
      id,
      idHash: new Uint8Array(await crypto.subtle.digest('SHA-256', id)),
      accountId,
      credentialId,
      deviceWrappedViewKey: new Uint8Array(0),
    };
    this.sessions.push(session);
    browser.session = session;
  }

  private readonly argon2 = { memoryKib: 64, iterations: 1, parallelism: 1, hashBytes: 32 };

  /** Takes the solved account challenge of the call: one use, and the counter must solve it. */
  private takeProof(ctx: HandlerContext): void {
    const header = ctx.requestHeader.get(proofHeader) ?? '';
    this.proofs.push(header);
    const [token, counter] = header.split('.');
    const nonce = this.challenges.get(token);
    this.challenges.delete(token);
    const solved =
      nonce !== undefined &&
      /^\d+$/.test(counter ?? '') &&
      accountPowCounter({ nonce, difficultyBits: this.challengeBits, ...this.argon2 }, BigInt(counter), 1n) === BigInt(counter);
    if (!solved) {
      throw new ConnectError('solve the account challenge first', Code.PermissionDenied);
    }
  }

  /** Takes the step-up token of the call, as the server does: one use, only for its session. */
  private takeStepUp(browser: Browser, ctx: HandlerContext): void {
    const token = ctx.requestHeader.get(stepUpHeader) ?? '';
    const session = this.stepUpTokens.get(token);
    this.stepUpTokens.delete(token);
    if (session === undefined || session !== browser.session) {
      throw new ConnectError('confirm with a passkey first', Code.PermissionDenied);
    }
    this.steppedUp.push(ctx.method.name);
  }

  private passkey(browser: Browser) {
    return {
      beginStepUp: () => {
        const account = this.account(browser);
        const challenge = toBase64Url(crypto.getRandomValues(new Uint8Array(32)));
        this.stepUpChallenges.set(challenge, browser.session as ServerSession);
        return {
          optionsJson: JSON.stringify({
            publicKey: {
              challenge,
              rpId: 'localhost',
              userVerification: 'required',
              allowCredentials: [...account.vaultKeys.values()].map((k) => ({ type: 'public-key', id: toBase64Url(k.credentialId) })),
            },
          }),
        };
      },
      finishStepUp: (req: { credentialJson: string }) => {
        const account = this.account(browser);
        const credentialId = this.credentialFromJson(req.credentialJson);
        const clientData = JSON.parse(
          new TextDecoder().decode(fromBase64Url(JSON.parse(req.credentialJson).response.clientDataJSON)),
        ) as { challenge: string };
        const session = this.stepUpChallenges.get(clientData.challenge);
        this.stepUpChallenges.delete(clientData.challenge);
        if (session === undefined || session !== browser.session || !account.vaultKeys.has(toHex(credentialId))) {
          throw new ConnectError('the passkey did not pass the checks', Code.Unauthenticated);
        }
        const token = toBase64Url(crypto.getRandomValues(new Uint8Array(32)));
        this.stepUpTokens.set(token, session);
        return { stepUpToken: token };
      },
      listPasskeys: () => {
        const account = this.account(browser);
        const current = toHex((browser.session as ServerSession).credentialId);
        return {
          passkeys: [...account.vaultKeys.values()].map((k) =>
            create(PasskeySchema, {
              credentialId: k.credentialId,
              credentialName: account.passkeys.get(toHex(k.credentialId)) ?? '',
              createdAt: k.createdAt,
              current: toHex(k.credentialId) === current,
            }),
          ),
        };
      },
      deletePasskey: (req: { credentialId: Uint8Array }, ctx: HandlerContext) => {
        const account = this.account(browser);
        this.takeStepUp(browser, ctx);
        const id = toHex(req.credentialId);
        if (!account.vaultKeys.has(id)) {
          throw new ConnectError('the passkey is not known', Code.NotFound);
        }
        if (account.vaultKeys.size === 1) {
          throw new ConnectError('the last passkey of an account cannot be removed', Code.FailedPrecondition);
        }
        account.vaultKeys.delete(id);
        account.passkeys.delete(id);
        for (let at = this.sessions.length - 1; at >= 0; at--) {
          if (toHex(this.sessions[at].credentialId) === id) {
            this.sessions.splice(at, 1);
          }
        }
        return {};
      },
    };
  }

  private credentialFromJson(json: string): Uint8Array {
    const parsed = JSON.parse(json) as { rawId: string; clientExtensionResults: Record<string, unknown> };
    if ('prf' in parsed.clientExtensionResults) {
      throw new ConnectError('the credential carries PRF results', Code.InvalidArgument);
    }
    return fromBase64Url(parsed.rawId);
  }

  private auth(browser: Browser) {
    return {
      beginRegistration: (_req: unknown, ctx: HandlerContext) => {
        if (browser.session && this.sessions.includes(browser.session)) {
          this.takeStepUp(browser, ctx);
        } else {
          this.takeProof(ctx);
        }
        return {
          optionsJson: JSON.stringify({
            publicKey: {
              rp: { id: 'localhost', name: 'BitWindow' },
              user: { id: toBase64Url(crypto.getRandomValues(new Uint8Array(16))), name: 'wallet', displayName: 'wallet' },
              challenge: toBase64Url(crypto.getRandomValues(new Uint8Array(32))),
              pubKeyCredParams: [{ type: 'public-key', alg: -7 }],
              authenticatorSelection: { residentKey: 'required', userVerification: 'required' },
            },
          }),
        };
      },
      finishRegistration: async (req: {
        credentialJson: string;
        wrappedViewKey: Uint8Array;
        wrappedSeedKey: Uint8Array;
        credentialName: string;
      }) => {
        const credentialId = this.credentialFromJson(req.credentialJson);
        let account: Account;
        if (browser.session && this.sessions.includes(browser.session)) {
          account = this.account(browser);
        } else {
          account = {
            id: crypto.randomUUID(),
            passkeys: new Map(),
            vaultKeys: new Map(),
            wallets: new Map(),
            userData: new Map(),
          };
          this.accounts.set(account.id, account);
          await this.startSession(browser, account.id, credentialId);
        }
        account.passkeys.set(toHex(credentialId), req.credentialName);
        account.vaultKeys.set(
          toHex(credentialId),
          create(VaultKeySchema, {
            credentialId,
            wrappedViewKey: req.wrappedViewKey,
            wrappedSeedKey: req.wrappedSeedKey,
            createdAt: timestampNow(),
          }),
        );
        return { accountId: account.id, credentialId };
      },
      beginLogin: () => ({
        optionsJson: JSON.stringify({
          publicKey: {
            challenge: toBase64Url(crypto.getRandomValues(new Uint8Array(32))),
            rpId: 'localhost',
            userVerification: 'required',
          },
        }),
      }),
      finishLogin: async (req: { credentialJson: string }) => {
        const credentialId = this.credentialFromJson(req.credentialJson);
        for (const account of this.accounts.values()) {
          const key = account.vaultKeys.get(toHex(credentialId));
          if (key) {
            await this.startSession(browser, account.id, credentialId);
            return { credentialId, wrappedViewKey: key.wrappedViewKey, wrappedSeedKey: key.wrappedSeedKey };
          }
        }
        throw new ConnectError(noAccountMessage, Code.NotFound);
      },
      getSession: () => {
        const account = this.account(browser);
        const session = browser.session as ServerSession;
        return {
          accountId: account.id,
          credentialId: session.credentialId,
          deviceWrappedViewKey: session.deviceWrappedViewKey,
        };
      },
      setDeviceKey: (req: { deviceWrappedViewKey: Uint8Array }) => {
        this.account(browser);
        (browser.session as ServerSession).deviceWrappedViewKey = req.deviceWrappedViewKey;
        return {};
      },
      listSessions: () => {
        const account = this.account(browser);
        const sessions: Session[] = this.sessions
          .filter((s) => s.accountId === account.id)
          .map((s) =>
            create(SessionSchema, { idHash: s.idHash, credentialId: s.credentialId, current: s === browser.session }),
          );
        return { sessions };
      },
      revokeSession: (req: { idHash: Uint8Array }) => {
        const account = this.account(browser);
        const at = this.sessions.findIndex((s) => s.accountId === account.id && toHex(s.idHash) === toHex(req.idHash));
        if (at >= 0) {
          this.sessions.splice(at, 1);
        }
        return {};
      },
      logout: () => {
        const at = this.sessions.indexOf(browser.session as ServerSession);
        if (at >= 0) {
          this.sessions.splice(at, 1);
        }
        browser.session = undefined;
        return {};
      },
    };
  }

  private vault(browser: Browser) {
    return {
      getVault: () => {
        const account = this.account(browser);
        return {
          vaultKeys: [...account.vaultKeys.values()],
          wallets: [...account.wallets.values()],
          userData: [...account.userData.values()],
        };
      },
      putWallet: (
        req: { id: string; position: number; viewCiphertext: Uint8Array; seedCiphertext: Uint8Array },
        ctx: HandlerContext,
      ) => {
        const old = this.account(browser).wallets.get(req.id);
        if (
          old !== undefined &&
          (toHex(old.viewCiphertext) !== toHex(req.viewCiphertext) || toHex(old.seedCiphertext) !== toHex(req.seedCiphertext))
        ) {
          this.takeStepUp(browser, ctx);
        }
        const wallet = create(WalletSchema, { ...req, createdAt: timestampNow(), updatedAt: timestampNow() });
        this.account(browser).wallets.set(req.id, wallet);
        return { wallet };
      },
      deleteWallet: (req: { id: string }, ctx: HandlerContext) => {
        const account = this.account(browser);
        this.takeStepUp(browser, ctx);
        account.wallets.delete(req.id);
        return {};
      },
      putUserData: (req: { id: string; walletId: string; kind: number; ciphertext: Uint8Array }) => {
        const userData = create(UserDataSchema, { ...req, updatedAt: timestampNow() });
        this.account(browser).userData.set(req.id, userData);
        return { userData };
      },
      deleteUserData: (req: { id: string }) => {
        this.account(browser).userData.delete(req.id);
        return {};
      },
    };
  }

  private chain(browser: Browser) {
    return {
      getWalletState: (req: { addresses: Address[] }) => {
        this.account(browser);
        return { state: this.state(req.addresses) };
      },
      listTransactions: (req: { addresses: Address[] }) => {
        this.account(browser);
        const chains = new Set(req.addresses.map((a) => a.chain));
        return { transactions: this.transactions.filter((t) => chains.has(t.chain)) };
      },
      getTransactions: (req: { txids: Uint8Array[] }) => {
        this.account(browser);
        return {
          transactions: req.txids.map((txid) => {
            const raw = this.rawTransactions.get(toHex(txid));
            if (!raw) {
              throw new ConnectError('unknown txid', Code.NotFound);
            }
            return { txid, raw };
          }),
        };
      },
      getFeeEstimates: () => ({
        estimates: [
          { targetBlocks: 1, satPerVbyte: 5 },
          { targetBlocks: 6, satPerVbyte: 2 },
        ],
      }),
      broadcast: async (req: { chain: Chain; raw: Uint8Array }) => {
        this.account(browser);
        if (this.refuseBroadcast !== undefined) {
          const text = this.refuseBroadcast;
          this.refuseBroadcast = undefined;
          throw new ConnectError(`the node refused the transaction: ${text}`, Code.InvalidArgument);
        }
        this.broadcasts.push({ chain: req.chain, raw: req.raw });
        const txid = new Uint8Array(await crypto.subtle.digest('SHA-256', new Uint8Array(req.raw)));
        if (req.chain === Chain.TRUTHCOIN) {
          const { transaction } = JSON.parse(new TextDecoder().decode(req.raw));
          this.truthcoin.transactions.set(toHex(txid), JSON.stringify({ tx: transaction, block_hash: null }));
        }
        return { txid };
      },
    };
  }

  private watch(browser: Browser) {
    const server = this;
    return {
      async *watch(req: { addresses: Address[] }, ctx: { signal: AbortSignal }) {
        server.account(browser);
        server.watchOpens.push(req.addresses);
        const queue: WatchEvent[] = [];
        let wake: (() => void) | undefined;
        const watcher = (event: WatchEvent) => {
          queue.push(event);
          wake?.();
        };
        server.watchers.add(watcher);
        try {
          yield create(WatchEventSchema, { event: { case: 'state', value: server.state(req.addresses) } });
          while (!ctx.signal.aborted) {
            const event = queue.shift();
            if (event) {
              yield event;
              continue;
            }
            await new Promise<void>((resolve) => {
              wake = resolve;
              ctx.signal.addEventListener('abort', () => resolve(), { once: true });
            });
          }
        } finally {
          server.watchers.delete(watcher);
        }
      },
    };
  }
}

/** True if `needle` appears in `haystack`. */
export function containsBytes(haystack: Uint8Array, needle: Uint8Array): boolean {
  outer: for (let i = 0; i + needle.length <= haystack.length; i++) {
    for (let j = 0; j < needle.length; j++) {
      if (haystack[i + j] !== needle[j]) {
        continue outer;
      }
    }
    return true;
  }
  return false;
}
