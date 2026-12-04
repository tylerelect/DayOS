package main

/*
#cgo LDFLAGS: -lsqlite3
#include <sqlite3.h>
#include <stdlib.h>
static int bind_text(sqlite3_stmt *s, int i, const char *v) {
 return sqlite3_bind_text(s, i, v, -1, SQLITE_TRANSIENT);
}
*/
import "C"
import (
	"fmt"
	"unsafe"
)

type database struct{ p *C.sqlite3 }

func openDB(path string) (*database, error) {
	c := C.CString(path)
	defer C.free(unsafe.Pointer(c))
	d := &database{}
	if C.sqlite3_open_v2(c, &d.p, C.SQLITE_OPEN_READWRITE|C.SQLITE_OPEN_CREATE|C.SQLITE_OPEN_FULLMUTEX, nil) != C.SQLITE_OK {
		e := d.err()
		d.close()
		return nil, e
	}
	C.sqlite3_busy_timeout(d.p, 5000)
	for _, q := range []string{"PRAGMA journal_mode=WAL", "PRAGMA synchronous=FULL", "CREATE TABLE IF NOT EXISTS records(id TEXT PRIMARY KEY, seq INTEGER NOT NULL, payload TEXT NOT NULL)", "CREATE TABLE IF NOT EXISTS conflicts(id TEXT PRIMARY KEY, seq INTEGER NOT NULL, payload TEXT NOT NULL)", "CREATE TABLE IF NOT EXISTS receipts(id TEXT PRIMARY KEY, payload TEXT NOT NULL, request_hash TEXT NOT NULL)", "CREATE TABLE IF NOT EXISTS sequence(n INTEGER NOT NULL)", "INSERT INTO sequence SELECT 0 WHERE NOT EXISTS(SELECT 1 FROM sequence)", "CREATE TABLE IF NOT EXISTS tick_shadow(id TEXT PRIMARY KEY, payload TEXT NOT NULL)", "CREATE TABLE IF NOT EXISTS purged_ids(id TEXT PRIMARY KEY, expected INTEGER NOT NULL, revision INTEGER NOT NULL)", "CREATE INDEX IF NOT EXISTS records_seq ON records(seq)", "CREATE INDEX IF NOT EXISTS conflicts_seq ON conflicts(seq)", "CREATE INDEX IF NOT EXISTS conflicts_open_record ON conflicts(json_extract(payload, '$.local.id'), seq) WHERE json_extract(payload, '$.resolved')=0", "CREATE TABLE IF NOT EXISTS sync_history(seq INTEGER PRIMARY KEY, token TEXT NOT NULL)", "INSERT OR IGNORE INTO sync_history SELECT n, lower(hex(randomblob(16))) FROM sequence", "CREATE TABLE IF NOT EXISTS tick_publish(record_id TEXT NOT NULL, project_id TEXT NOT NULL, status TEXT NOT NULL, PRIMARY KEY(record_id,project_id))"} {
		if _, e := d.query(q); e != nil {
			d.close()
			return nil, e
		}
	}
	return d, nil
}
func (d *database) err() error { return fmt.Errorf("sqlite: %s", C.GoString(C.sqlite3_errmsg(d.p))) }
func (d *database) close() {
	if d.p != nil {
		C.sqlite3_close(d.p)
	}
}
func (d *database) query(q string, args ...string) ([][]string, error) {
	cs := C.CString(q)
	defer C.free(unsafe.Pointer(cs))
	var s *C.sqlite3_stmt
	if C.sqlite3_prepare_v2(d.p, cs, -1, &s, nil) != C.SQLITE_OK {
		return nil, d.err()
	}
	defer C.sqlite3_finalize(s)
	for i, a := range args {
		if len(a) > 0 && containsNUL(a) {
			return nil, fmt.Errorf("NUL in argument")
		}
		v := C.CString(a)
		r := C.bind_text(s, C.int(i+1), v)
		C.free(unsafe.Pointer(v))
		if r != C.SQLITE_OK {
			return nil, d.err()
		}
	}
	var rows [][]string
	for {
		switch C.sqlite3_step(s) {
		case C.SQLITE_DONE:
			return rows, nil
		case C.SQLITE_ROW:
			row := []string{}
			for i := 0; i < int(C.sqlite3_column_count(s)); i++ {
				p := C.sqlite3_column_text(s, C.int(i))
				n := C.sqlite3_column_bytes(s, C.int(i))
				row = append(row, C.GoStringN((*C.char)(unsafe.Pointer(p)), n))
			}
			rows = append(rows, row)
		default:
			return nil, d.err()
		}
	}
}
func containsNUL(s string) bool {
	for _, v := range s {
		if v == 0 {
			return true
		}
	}
	return false
}
