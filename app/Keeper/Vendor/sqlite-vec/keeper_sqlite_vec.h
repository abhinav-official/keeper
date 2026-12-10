#ifndef KEEPER_SQLITE_VEC_H
#define KEEPER_SQLITE_VEC_H
#include <sqlite3.h>
/* Initialize sqlite-vec (pinned v0.1.6 amalgamation) on an open db connection.
 * Returns SQLite result code (SQLITE_OK on success). */
int keeper_sqlite_vec_init(sqlite3 *db);
#endif
