import operations;
import std.stdio;
import log;

int main(string[] args) {
  if (args.length == 1) {
    log.error("Not enough args provided.");
    return 2;
  }

  string accessArgsMember(int index) {
    import core.stdc.stdlib : exit;

    if (index >= args.length) {
      log.error("Not enough args provided.");
      exit(2);
    }

    return args[index];
  }

  int skip = 1;
  int argIndex = 0;
  string root = "/";

  Operation[] ops;

  Operation instOp;
  instOp.type = OperationType.InstallLocal;

  foreach (arg; args) {
    argIndex++;

    if (skip > 0) {
      skip--;
      continue;
    }

    if (arg == "--root") {
      root = accessArgsMember(argIndex);
      skip = 1;
    }

    if (arg == "install") {
      if (accessArgsMember(argIndex) != "--local") {
        log.error("Only install --local is supported for now.");
        return 2;
      }

      instOp.selections ~= accessArgsMember(argIndex + 1);
      skip = 2;
    }
  }

  if (instOp.selections.length != 0) {
    ops ~= instOp;
  }

  return runOperations(ops, root);
}
