#include "../../includes/packet.h"
#include "../../includes/buffer.h"
#include "../../includes/socket.h"

interface Consumer {
    command uint8_t* read(socket_t fd);
    command uint16_t length(socket_t fd);
    // Bytes buffered for fd, without consuming them (length() consumes)
    command uint16_t available(socket_t fd);
    command void pauseConsumer(socket_t fd);
    command void resumeConsumer(socket_t fd);
    // Project 3 test mode: accept connections on this listener and drain them.
    // Sockets not obtained this way are never read by the Consumer.
    command void watchListener(socket_t listenFd);

    command void tick();
}