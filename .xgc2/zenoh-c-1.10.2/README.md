# Native helper lock

The C binding generates a reduced Cargo dependency graph for the helper
that emits opaque types. The build checks both the original archive lock
and the generated helper lock against zenoh.lock.
