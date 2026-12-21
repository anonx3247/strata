/* The C library calls that keep a solver process: start it on a socket pair, write to it, wait on it, read it and end it. */

/* The two ends socketpair gives. */
struct descriptor_pair { int first; int second; };

/* One descriptor poll waits on: the events asked for and those that happened. */
struct poll_request { int descriptor; short events; short returned; };

/* Starts the program `file` with `arguments`, its id written to `process`. */
int posix_spawnp(int *process, const char *file, void **actions, void **attributes, void *arguments, void *environment);

/* Makes an empty list of file actions. */
int posix_spawn_file_actions_init(void **actions);

/* Frees a list of file actions. */
int posix_spawn_file_actions_destroy(void **actions);

/* Adds an action that copies `descriptor` to `target` in the child. */
int posix_spawn_file_actions_adddup2(void **actions, int descriptor, int target);

/* Adds an action that opens `path` as `descriptor` in the child. */
int posix_spawn_file_actions_addopen(void **actions, int descriptor, const char *path, int flags, unsigned short mode);

/* Makes empty spawn attributes. */
int posix_spawnattr_init(void **attributes);

/* Frees spawn attributes. */
int posix_spawnattr_destroy(void **attributes);

/* Sets the flags of spawn attributes. */
int posix_spawnattr_setflags(void **attributes, short flags);

/* Makes a pair of connected sockets. */
int socketpair(int domain, int kind, int protocol, struct descriptor_pair *pair);

/* Sets an option of a socket. */
int setsockopt(int socket, int level, int option, int *value, unsigned int length);

/* Writes bytes to a socket. */
long send(int socket, const void *bytes, unsigned long length, int flags);

/* Reads bytes from a socket into a buffer. */
long recv(int socket, void *buffer, unsigned long room, int flags);

/* Closes a descriptor. */
int close(int descriptor);

/* Waits until descriptors are ready or the time passes. */
int poll(struct poll_request *request, unsigned int count, int milliseconds);

/* A copy of a NUL-terminated text, to free. */
void *strdup(const char *text);

/* A block of `bytes` bytes, to free. */
void *malloc(unsigned long bytes);

/* Frees a block. */
void free(void *block);

/* Sends a signal to a process. */
int kill(int process, int signal);

/* Waits for a process to end. */
int waitpid(int process, int *status, int options);

/* Makes a folder only its owner can open, named by `template` with its last six `X`s replaced, and writes the name into `template`. */
char *mkdtemp(char *template);

/* Removes an empty folder. */
int rmdir(const char *path);
