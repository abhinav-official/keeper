/*
 * keeper_sqlite_vec.c
 * Compiles the vendored sqlite-vec amalgamation (pinned v0.1.6) and exposes
 * an init helper for Swift. Compiled as SQLITE_CORE so it uses sqlite3.h.
 */
#define SQLITE_CORE 1
#include "sqlite-vec.c"

int keeper_sqlite_vec_init(sqlite3 *db) {
    char *err = NULL;
    return sqlite3_vec_init(db, &err, NULL);
}
