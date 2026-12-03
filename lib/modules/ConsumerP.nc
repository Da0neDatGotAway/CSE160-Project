#include <stddef.h>

module ConsumerP {
  provides interface Consumer;
  uses interface Transport;
}

implementation {
  uint32_t i = 0;
  uint32_t j = 0;
  uint16_t chunkStart = 0;
  uint16_t chunkLength = 0;
  char printChunk[17];
  buffer_t buffer[MAX_NUM_OF_SOCKETS];
  uint8_t paused[MAX_NUM_OF_SOCKETS];
  // Only sockets this module accepted itself are read, so the Consumer never
  // steals bytes from sockets owned by another application (e.g. the echo app).
  uint8_t owned[MAX_NUM_OF_SOCKETS];
  uint8_t watched[MAX_NUM_OF_SOCKETS];

    command void Consumer.watchListener(socket_t listenFd) {
        if (listenFd < MAX_NUM_OF_SOCKETS) {
            watched[listenFd] = 1;
        }
    }

    // Accept every completed connection waiting on watched listeners (bounded).
    void acceptWatched() {
        uint8_t lfd;
        uint8_t tries;
        int8_t fd;
        for (lfd = 0; lfd < MAX_NUM_OF_SOCKETS; lfd++) {
            if (!watched[lfd]) {
                continue;
            }
            for (tries = 0; tries < MAX_NUM_OF_SOCKETS; tries++) {
                fd = call Transport.accept(lfd);
                if (fd < 0) {
                    break; // SOCK_EWOULDBLOCK or an error
                }
                owned[fd] = 1;
                paused[fd] = 0;
                buffer[fd].buffpos = 0;
                buffer[fd].bufferlen = 0;
            }
        }
    }

    command uint8_t* Consumer.read(socket_t fd) {
        //return the current buffer pointer
        if (fd >= MAX_NUM_OF_SOCKETS) {
            return NULL;
        }
        buffer[fd].socket = fd;
        dbg(GENERAL_CHANNEL, "Reading from socket %d, bufferlen: %d, buffpos: %d\n", fd, buffer[fd].bufferlen, buffer[fd].buffpos);
        return buffer[fd].buffer;
    }

    command uint16_t Consumer.length(socket_t fd) {
        if (fd >= MAX_NUM_OF_SOCKETS) {
            return 0;
        }
        j = buffer[fd].buffpos;
        buffer[fd].buffpos = 0;
        buffer[fd].bufferlen = 0;
        return j;
    }

    command uint16_t Consumer.available(socket_t fd) {
        if (fd >= MAX_NUM_OF_SOCKETS) {
            return 0;
        }
        return buffer[fd].buffpos;
    }

    command void Consumer.pauseConsumer(socket_t fd) {
        if (fd < MAX_NUM_OF_SOCKETS) {
            paused[fd] = 1;
        }
    }

    command void Consumer.resumeConsumer(socket_t fd) {
        if (fd < MAX_NUM_OF_SOCKETS) {
            paused[fd] = 0;
        }
    }

    command void Consumer.tick() {
        int16_t r;
        acceptWatched();
        //read from the transport buffer and store it in the buffer
        for (i = 0; i < MAX_NUM_OF_SOCKETS; i++) {
            buffer[i].socket = i;
            if (!owned[i] || paused[i]) {
                continue;
            }
            if (buffer[i].buffpos >= BUFFER_SIZE) {
                continue;
            }
            r = call Transport.read(i, (uint8_t*)&(buffer[i].buffer[buffer[i].buffpos]), BUFFER_SIZE - buffer[i].buffpos);
            if (r == 0) {
                // EOF (capacity > 0 here): peer closed and everything is read. Close our side
                // so the transport can free the slot; already-read bytes stay in buffer[i].
                dbg(GENERAL_CHANNEL, "EOF on socket %d, closing\n", i);
                call Transport.close(i);
                owned[i] = 0;
                continue;
            }
            if (r < 0) {
                if (r != SOCK_EWOULDBLOCK) {
                    owned[i] = 0; // socket gone or failed: stop polling it
                }
                continue;
            }
            j = (uint32_t)r;
            buffer[i].buffpos += j;
            buffer[i].bufferlen = buffer[i].buffpos;
            if (buffer[i].buffpos < BUFFER_SIZE) {
                buffer[i].buffer[buffer[i].buffpos] = 0;
            }
            if (j > 0) {
                dbg(GENERAL_CHANNEL, "Read %d bytes from socket %d, buffpos now %d\n", j, buffer[i].socket, buffer[i].buffpos);
            }
        }
    }
}