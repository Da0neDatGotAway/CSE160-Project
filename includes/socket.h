#ifndef __SOCKET_H__
#define __SOCKET_H__

enum{
    MAX_NUM_OF_SOCKETS = 10,
    EPHEMERAL_PORT_START = 100, // connect() on an unbound socket picks a free port from here up
    ROOT_SOCKET_ADDR = 255,
    ROOT_SOCKET_PORT = 255,
    SOCKET_BUFFER_SIZE = 128,
    SOCKET_RESEND = 10000,
    SOCKET_MAX_ATTEMPTS = 5,
    DATA_SIZE = 13,
};

// socket() result when the descriptor table is full (never a valid descriptor).
enum{
    SOCKET_INVALID = MAX_NUM_OF_SOCKETS,
    NO_LISTENER = 255,                           // listenerFd value for sockets not created by a listener
    MAX_BACKLOG = MAX_NUM_OF_SOCKETS - 1,        // listener itself takes one slot
};

// Socket call results. >= 0 is success (fd, byte count, or SOCK_OK); < 0 is one of these.
// read() with a positive capacity returns 0 only at EOF (peer closed, buffer drained).
enum{
    SOCK_OK          =  0,
    SOCK_EBADF       = -1, // invalid descriptor
    SOCK_EINVAL      = -2, // invalid state or address
    SOCK_EADDRINUSE  = -3, // bind: local port already taken
    SOCK_ENORES      = -4, // no resources (no free local port)
    SOCK_ECONNFAIL   = -5, // connection failed
    SOCK_EWOULDBLOCK = -6, // nothing possible right now, retry later
};

// status() results for a connecting/connected socket
enum{
    SOCK_ST_CONNECTING  = 1,
    SOCK_ST_ESTABLISHED = 2,
    SOCK_ST_FAILED      = 3,
    SOCK_ST_CLOSING     = 4, // close() called; becomes EBADF once cleanup finishes
};

// Socket-layer acceptance bookkeeping, separate from transport state.
enum accept_state{
    ACC_NONE = 0,        // not an incoming connection (client socket or listener)
    ACC_HANDSHAKING = 1, // SYN received, handshake not complete; not returnable by accept
    ACC_READY = 2,       // handshake complete, waiting for the application to accept
    ACC_ACCEPTED = 3,    // already returned by accept
};

enum flag{
    SYN = 1,
    SYN_ACK = 2,
    DATA = 3,
    CLOSE = 4,
};

enum socket_state{
    CLOSED,
    LISTEN,
    ESTABLISHED,
    SYN_SENT,
    SYN_RCVD,
};

enum close_state{
    NO_CLOSE=0,
    LOCAL_CLOSE=1,
    RECEIVE_CLOSE=2,
    //Waits to close the connection until some time has passed and will respond if messaged in that time
    AWAIT_CLOSE=3,
};


typedef nx_uint8_t nx_socket_port_t;
typedef uint8_t socket_port_t;

// socket_addr_t is a simplified version of an IP connection.
typedef nx_struct socket_addr_t{
    nx_socket_port_t port;
    nx_uint16_t addr;
}socket_addr_t;


// File descripter id. Each id is associated with a socket_store_t
typedef uint8_t socket_t;

// State of a socket. 
typedef struct socket_store_t{
    uint8_t flag;
    enum socket_state state;
    socket_addr_t dest;

    uint8_t failedAttempts;

    // This is the sender portion.
    uint8_t sendBuff[SOCKET_BUFFER_SIZE];
    uint8_t lastWritten;
    uint8_t lastAck;
    uint8_t lastSent;

    // This is the receiver portion
    uint8_t rcvdBuff[SOCKET_BUFFER_SIZE];
    uint8_t maxRead;
    uint8_t lastByteRcvd;

    uint8_t recieveWindow;
    uint32_t lastRecievedTime;

    //It would be cool if this was a socket_state, but since everything relies on established state and multi state isn't a thing this is the best we got for now
    uint8_t closeState;

    // Socket-layer bookkeeping
    uint8_t srcPort;     // local port: sent as the TCP source port, matched against incoming destination port
    uint8_t bound;       // srcPort is valid
    uint8_t failed;      // connect gave up; fd kept so the app can see it, freed by close()
    uint8_t appClosed;   // app called close(); only then may the transport release the slot
    uint8_t allocated;   // descriptor handed out by socket()/bind() or created for an incoming SYN
    uint8_t listenerFd;  // listener that owns this incoming connection, or NO_LISTENER
    uint8_t acceptState; // enum accept_state
    uint8_t backlog;     // listeners only: max connections handshaking + waiting for accept
}socket_store_t;

#endif
