import operations;
import std.stdio;
import rac.repo;
import rac;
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

  bool neverInteract = false;
  string root = "/";
  Operation[] ops;

  Operation instOp;
  instOp.type = OperationType.InstallLocal;

  Operation delOp;
  delOp.type = OperationType.Delete;

  foreach (arg; args) {
    argIndex++;

    if (skip > 0) {
      skip--;
      continue;
    }

    if (arg == "--never-interact") {
      neverInteract = true;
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

    if (arg == "repo") {
      if (accessArgsMember(argIndex) == "generate") {
        generatePackageList(
          accessArgsMember(argIndex+1),
          accessArgsMember(argIndex+2),
          accessArgsMember(argIndex+3),

          LogFunctions(
            &log.verbose, &log.error,
            &log.info, &log.warn,
            &log.done, &log.ok
          )
        );
      } else {
        log.error("Invalid arguments");
      }

      skip = 3;
    }

    if (arg == "delete") {
      delOp.selections ~= accessArgsMember(argIndex);
    }
  }

  foreach (opT; [instOp, delOp]) {
    if (opT.selections.length != 0) {
      ops ~= opT;
      skip = 1;
    }
  }

  return ops.length > 0 ? runOperations(ops, root, neverInteract) : 0;
}
