module operations;
import rac;
import rac.install;
import log;

struct Operation {
  OperationType type;
  string[] selections;
}

enum OperationType {
  InstallLocal
}

int runOperations(Operation[] ops) {
  Rac rac = new Rac(
    &log.verbose, &log.error, &log.info, &log.warn, &log.done, &log.ok
  );

  foreach (op; ops) {
    if (op.type == OperationType.InstallLocal) {
      foreach (path; op.selections) {
        if (installPackageFromFile(path) != 0) {
          return 1;
        }
      }
    }
  }

  return 0;
}
