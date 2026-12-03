configuration StreamAppC {
  provides interface StreamApp;
}

implementation {
  components StreamAppP;
  StreamApp = StreamAppP;

  components TransportC;
  StreamAppP.Transport -> TransportC;

  // Server side reuses the Project 3 Consumer (accept, read, pause/resume, close on EOF)
  // and InputBuffer (echo writes with partial-write retry).
  components ConsumerC;
  StreamAppP.Consumer -> ConsumerC;

  components InputBufferC;
  StreamAppP.InputBuffer -> InputBufferC;
}
