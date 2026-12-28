import type { DescMethod } from '@bufbuild/protobuf';
import { Code, ConnectError, type Transport } from '@connectrpc/connect';
import { publicReadMethods } from '@/lib/wallet/public-read';

const procedure = (method: DescMethod) => `${method.parent.typeName}/${method.name}`;

const readProcedures = new Set(
  Object.values(publicReadMethods).flatMap(({ service, methods }) => {
    const byName: Record<string, DescMethod> = service.method;
    return (methods as readonly string[]).map((m) => `${service.typeName}/${byName[m].name}`);
  }),
);

/** The node procedures that the public mode transport sends to the server read forward. */
export function isPublicRead(method: DescMethod): boolean {
  return readProcedures.has(procedure(method));
}

/**
 * The transport of the node clients in public mode. The browser wallet answers its own procedures, the server
 * read forward answers the public reads, and it refuses all other procedures.
 */
export function publicNodeTransport(options: {
  /** Answers the procedures of `local`. */
  wallet: Transport;
  local: ReadonlySet<string>;
  /** The server, for the public reads. */
  server: Transport;
}): Transport {
  const pick = (method: DescMethod): Transport => {
    const name = procedure(method);
    if (options.local.has(name)) {
      return options.wallet;
    }
    if (readProcedures.has(name)) {
      return options.server;
    }
    throw new ConnectError(`public mode has no ${name}`, Code.Unimplemented);
  };
  return {
    unary: async (method, signal, timeoutMs, header, input, contextValues) =>
      pick(method).unary(method, signal, timeoutMs, header, input, contextValues),
    stream: async (method, signal, timeoutMs, header, input, contextValues) =>
      pick(method).stream(method, signal, timeoutMs, header, input, contextValues),
  };
}
