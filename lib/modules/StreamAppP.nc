#include "../../includes/socket.h"
#include "../../includes/buffer.h"

/**
 * Project 4 text echo application.
 *
 * Server: socket/bind/listen, then the Project 3 Consumer accepts and reads the
 *   connections (watchListener) and this module moves each received chunk into the
 *   InputBuffer, which writes it back and retries partial writes.
 * Client: talks to the socket interface directly. Writes up to WRITE_CHUNK bytes per
 *   tick (advancing by the returned count) and reads/validates READ_CHUNK bytes per
 *   tick while still sending.
 *
 * Message (generated per offset, never stored): msgLen bytes, byte k is
 *   '\n'                 if k == msgLen-1  (the only newline)
 *   tag                  if k % 16 == 0
 *   'a' + k % 26         otherwise   ('A' + k % 26 for the extra message)
 *
 * Server echo assumes < BUFFER_SIZE (2048) bytes per connection are ever waiting
 * to be echoed; the client only sends MSG_LEN + EXTRA_LEN and waits for its echo.
 */
module StreamAppP{
   provides interface StreamApp;
   uses interface Transport;
   uses interface Consumer;
   uses interface InputBuffer;
}

implementation{
   enum{
      MSG_LEN = 256,     // main message length, including the final '\n'
      EXTRA_LEN = 16,    // short follow-up message for the close-isolation test
      MAX_CLIENTS = 2,   // client connection records per node
      WRITE_CHUNK = 31,  // max bytes offered per write()
      READ_CHUNK = 7,    // read() capacity on the client
      NO_FD = 255,
   };

   typedef struct client_t{
      uint8_t inUse;
      socket_t fd;
      uint8_t localPort;
      char tag;
      uint8_t connected;
      uint8_t started;
      uint8_t holdOpen;   // keep the connection open after the echo is validated
      uint8_t echoDone;   // current message fully echoed
      uint8_t closing;    // close() called, waiting for status() == EBADF
      uint8_t mismatch;
      uint16_t msgLen;    // MSG_LEN, or EXTRA_LEN for the extra message
      uint16_t sendOff;   // next message byte to offer to write()
      uint16_t checkOff;  // next echoed byte to verify
   } client_t;

   client_t clients[MAX_CLIENTS];
   socket_t listenFd = NO_FD;
   uint16_t echoed[MAX_NUM_OF_SOCKETS]; // server: bytes received and queued for echo, per fd

   uint8_t msgByte(client_t* c, uint16_t k){
      if(k == c->msgLen - 1){
         return '\n';
      }
      if(k % 16 == 0){
         return (uint8_t)c->tag;
      }
      return (uint8_t)((c->msgLen == EXTRA_LEN ? 'A' : 'a') + (k % 26));
   }

   //Connection failed, was lost, or ended early: report, close, free the record
   void abortClient(client_t* c, char* reason, int16_t detail){
      dbg(P4_APP_CHANNEL, "node=%d fd=%d %s tag=%c detail=%d checked=%d/%d\n",
          TOS_NODE_ID, c->fd, reason, c->tag, detail, c->checkOff, c->msgLen);
      call Transport.close(c->fd);
      c->inUse = 0;
   }

   client_t* findClient(uint8_t localPort){
      uint8_t n;
      for(n = 0; n < MAX_CLIENTS; n++){
         if(clients[n].inUse && clients[n].localPort == localPort){
            return &clients[n];
         }
      }
      return NULL;
   }

   //Print exactly len bytes (no NUL terminator); the newline is shown as \n to keep one line per read
   void printText(socket_t fd, uint8_t* data, uint16_t len){
      uint16_t k;
      dbg(P4_APP_CHANNEL, "node=%d fd=%d RECV count=%d text=\"", TOS_NODE_ID, fd, len);
      for(k = 0; k < len; k++){
         if(data[k] == '\n'){
            dbg_clear(P4_APP_CHANNEL, "\\n");
         }else{
            dbg_clear(P4_APP_CHANNEL, "%c", data[k]);
         }
      }
      dbg_clear(P4_APP_CHANNEL, "\"\n");
   }

   command void StreamApp.server(uint8_t port){
      socket_addr_t addr;
      socket_t fd;
      int8_t r;
      if(listenFd != NO_FD){
         dbg(P4_APP_CHANNEL, "node=%d SERVER already running on fd %d\n", TOS_NODE_ID, listenFd);
         return;
      }
      fd = call Transport.socket();
      if(fd == SOCKET_INVALID){
         dbg(P4_APP_CHANNEL, "node=%d SERVER_FAILED no free descriptor\n", TOS_NODE_ID);
         return;
      }
      addr.addr = TOS_NODE_ID;
      addr.port = port;
      r = call Transport.bind(fd, &addr);
      if(r == SOCK_OK){
         r = call Transport.listen(fd, 2);
      }
      if(r != SOCK_OK){
         dbg(P4_APP_CHANNEL, "node=%d fd=%d SERVER_FAILED port=%d err=%d\n", TOS_NODE_ID, fd, port, r);
         call Transport.close(fd);
         return;
      }
      listenFd = fd;
      call Consumer.watchListener(fd);
      dbg(P4_APP_CHANNEL, "node=%d fd=%d LISTEN local=%d:%d\n", TOS_NODE_ID, fd, TOS_NODE_ID, port);
   }

   command void StreamApp.client(uint8_t localPort, uint8_t serverNode, uint8_t serverPort, char tag){
      socket_addr_t addr;
      client_t* c = NULL;
      socket_t fd;
      uint8_t n;
      int8_t r;
      for(n = 0; n < MAX_CLIENTS; n++){
         if(!clients[n].inUse){
            c = &clients[n];
            break;
         }
      }
      if(c == NULL){
         dbg(P4_APP_CHANNEL, "node=%d CLIENT_FAILED local port %d: no free client record\n", TOS_NODE_ID, localPort);
         return;
      }
      fd = call Transport.socket();
      if(fd == SOCKET_INVALID){
         dbg(P4_APP_CHANNEL, "node=%d CLIENT_FAILED local port %d: no free descriptor\n", TOS_NODE_ID, localPort);
         return;
      }
      addr.addr = TOS_NODE_ID;
      addr.port = localPort;
      r = call Transport.bind(fd, &addr);
      if(r == SOCK_OK){
         addr.addr = serverNode;
         addr.port = serverPort;
         r = call Transport.connect(fd, &addr);
      }
      if(r != SOCK_OK){
         dbg(P4_APP_CHANNEL, "node=%d fd=%d CLIENT_FAILED local port %d err=%d\n", TOS_NODE_ID, fd, localPort, r);
         call Transport.close(fd);
         return;
      }
      memset(c, 0, sizeof(client_t));
      c->inUse = 1;
      c->fd = fd;
      c->localPort = localPort;
      c->tag = tag;
      c->msgLen = MSG_LEN;
      dbg(P4_APP_CHANNEL, "node=%d fd=%d CLIENT local=%d:%d remote=%d:%d tag=%c connecting\n",
          TOS_NODE_ID, fd, TOS_NODE_ID, localPort, serverNode, serverPort, tag);
   }

   command void StreamApp.start(uint8_t localPort, uint8_t holdOpen){
      client_t* c = findClient(localPort);
      if(c == NULL){
         dbg(P4_APP_CHANNEL, "node=%d START: no client on local port %d\n", TOS_NODE_ID, localPort);
         return;
      }
      if(!c->started){
         c->started = 1;
         c->holdOpen = holdOpen;
         dbg(P4_APP_CHANNEL, "node=%d fd=%d START tag=%c bytes=%d holdOpen=%d\n", TOS_NODE_ID, c->fd, c->tag, c->msgLen, holdOpen);
      }else if(c->echoDone && c->holdOpen && !c->closing){
         //Second start on a held-open client: short extra message, then close
         c->msgLen = EXTRA_LEN;
         c->sendOff = 0;
         c->checkOff = 0;
         c->echoDone = 0;
         c->holdOpen = 0;
         dbg(P4_APP_CHANNEL, "node=%d fd=%d START_EXTRA tag=%c bytes=%d\n", TOS_NODE_ID, c->fd, c->tag, c->msgLen);
      }
   }

   //Move each chunk the Consumer has read into the InputBuffer, which echoes it back
   void serviceServer(){
      uint8_t fd;
      uint16_t n;
      uint8_t* p;
      int8_t st;
      if(listenFd == NO_FD){
         return;
      }
      for(fd = 0; fd < MAX_NUM_OF_SOCKETS; fd++){
         if(fd == listenFd){
            continue;
         }
         n = call Consumer.available(fd);
         if(n > 0){
            p = call Consumer.read(fd);
            n = call Consumer.length(fd);
            printText(fd, p, n);
            call InputBuffer.write(fd, p, n);
            echoed[fd] += n;
         }else if(echoed[fd] > 0){
            //Consumer closes the socket on EOF; report once when that starts
            st = call Transport.status(fd);
            if(st == SOCK_ST_CLOSING || st == SOCK_EBADF){
               dbg(P4_APP_CHANNEL, "node=%d fd=%d SERVER_DONE echoed=%d\n", TOS_NODE_ID, fd, echoed[fd]);
               echoed[fd] = 0;
            }
         }
      }
   }

   void serviceClient(client_t* c){
      uint8_t chunk[WRITE_CHUNK];
      uint8_t rbuf[READ_CHUNK];
      uint16_t n;
      uint16_t k;
      int16_t r;
      int8_t st;

      st = call Transport.status(c->fd);

      //Orderly completion: success is only reported once close has finished
      if(c->closing){
         if(st == SOCK_EBADF){
            dbg(P4_APP_CHANNEL, "node=%d fd=%d %s tag=%c checked=%d closed\n",
                TOS_NODE_ID, c->fd, c->mismatch ? "FAILED" : "SUCCESS", c->tag, c->checkOff);
            c->inUse = 0;
         }
         return;
      }

      if(!c->connected){
         if(st == SOCK_ST_ESTABLISHED){
            c->connected = 1;
            dbg(P4_APP_CHANNEL, "node=%d fd=%d CONNECTED tag=%c\n", TOS_NODE_ID, c->fd, c->tag);
         }else if(st != SOCK_ST_CONNECTING){
            abortClient(c, "CONNECT_FAILED", st);
         }
         return;
      }
      if(st != SOCK_ST_ESTABLISHED){
         abortClient(c, "CONNECTION_LOST", st);
         return;
      }
      if(!c->started || c->echoDone){
         return;
      }

      //Bounded write from the current offset; retry only the unaccepted suffix next time
      if(c->sendOff < c->msgLen){
         n = c->msgLen - c->sendOff;
         if(n > WRITE_CHUNK){
            n = WRITE_CHUNK;
         }
         for(k = 0; k < n; k++){
            chunk[k] = msgByte(c, c->sendOff + k);
         }
         r = call Transport.write(c->fd, chunk, n);
         if(r > 0){
            dbg(P4_APP_CHANNEL, "node=%d fd=%d WRITE requested=%d accepted=%d%s\n",
                TOS_NODE_ID, c->fd, n, r, (r < (int16_t)n) ? " PARTIAL" : "");
            c->sendOff += r;
         }else if(r != SOCK_EWOULDBLOCK){
            dbg(P4_APP_CHANNEL, "node=%d fd=%d WRITE_ERROR err=%d\n", TOS_NODE_ID, c->fd, r);
         }
      }

      //Read the echo while still sending, and check every byte against the generator
      r = call Transport.read(c->fd, rbuf, READ_CHUNK);
      if(r > 0){
         for(k = 0; k < (uint16_t)r; k++){
            if(!c->mismatch && rbuf[k] != msgByte(c, c->checkOff + k)){
               c->mismatch = 1;
               dbg(P4_APP_CHANNEL, "node=%d fd=%d ECHO_MISMATCH offset=%d expected=%d got=%d\n",
                   TOS_NODE_ID, c->fd, c->checkOff + k, msgByte(c, c->checkOff + k), rbuf[k]);
            }
         }
         c->checkOff += r;
         dbg(P4_APP_CHANNEL, "node=%d fd=%d READ count=%d checked=%d/%d\n", TOS_NODE_ID, c->fd, r, c->checkOff, c->msgLen);
      }else if(r == 0){
         abortClient(c, "UNEXPECTED_EOF", 0);
         return;
      }

      if(c->checkOff >= c->msgLen){
         c->echoDone = 1;
         if(c->mismatch){
            dbg(P4_APP_CHANNEL, "node=%d fd=%d ECHO_FAIL tag=%c bytes=%d\n", TOS_NODE_ID, c->fd, c->tag, c->checkOff);
         }else{
            dbg(P4_APP_CHANNEL, "node=%d fd=%d ECHO_OK tag=%c bytes=%d\n", TOS_NODE_ID, c->fd, c->tag, c->checkOff);
         }
         if(c->holdOpen && !c->mismatch){
            dbg(P4_APP_CHANNEL, "node=%d fd=%d HOLD_OPEN (start again to send the extra message)\n", TOS_NODE_ID, c->fd);
         }else{
            call Transport.close(c->fd);
            c->closing = 1;
         }
      }
   }

   command void StreamApp.tick(){
      uint8_t n;
      serviceServer();
      for(n = 0; n < MAX_CLIENTS; n++){
         if(clients[n].inUse){
            serviceClient(&clients[n]);
         }
      }
   }
}
