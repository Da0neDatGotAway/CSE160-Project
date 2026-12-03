#include "../../includes/packet.h"
#include "../../includes/socket.h"

/**
 * Project 4 text echo application. Uses the Transport socket interface only.
 * Pause/resume of one accepted server socket reuses Consumer.pauseConsumer /
 * resumeConsumer (the existing CMD_TEST_PAUSE / CMD_TEST_RESUME commands).
 */
interface StreamApp{
   // Echo server: socket, bind(port), listen. Accepted sockets are echoed back.
   command void server(uint8_t port);

   // Prepare one client: socket, bind(localPort), connect(serverNode:serverPort).
   // Sending waits for start(). Calling this twice gives two independent connections.
   command void client(uint8_t localPort, uint8_t serverNode, uint8_t serverPort, char tag);

   // First call: begin sending the 256-byte message once connected.
   //   holdOpen = 1 keeps the connection open after the echo is validated.
   // Second call on a held-open client: send a short extra message, validate it, then close.
   command void start(uint8_t localPort, uint8_t holdOpen);

   // Bounded amount of work for every connection; called from Node's periodic timer.
   command void tick();
}
