#ANDES Lab - University of California, Merced
#Author: UCM ANDES Lab
#$Author: abeltran2 $
#$LastChangedDate: 2014-08-31 16:06:26 -0700 (Sun, 31 Aug 2014) $
#! /usr/bin/python
import sys

from TOSSIM import *
from CommandMsg import *

class TestSim:
    moteids=[]
    # COMMAND TYPES
    CMD_PING = 0
    CMD_NEIGHBOR_DUMP = 1
    CMD_ROUTE_DUMP=3
    CMD_TEST_CLIENT=4
    CMD_TEST_SERVER=5
    CMD_APP_CLIENT=10
    CMD_WRITE=11
    CMD_CLOSE=12
    CMD_READ=13
    CMD_PRINT_SOCKET=14
    CMD_TEST_CLOSE=15
    CMD_TEST_PAUSE=16
    CMD_TEST_RESUME=17
    CMD_STREAM_SERVER=18
    CMD_STREAM_CLIENT=19
    CMD_STREAM_START=20
    CMD_SOCK_READ=21

    # CHANNELS - see includes/channels.h
    COMMAND_CHANNEL="command";
    GENERAL_CHANNEL="general";

    # Project 1
    NEIGHBOR_CHANNEL="neighbor";
    FLOODING_CHANNEL="flooding";

    # Project 2
    ROUTING_CHANNEL="routing";

    # Project 3
    TRANSPORT_CHANNEL="transport";
    DEBUG_TRANSPORT_CHANNEL="dbgtrans"

    # Project 4
    P4_APP_CHANNEL="Project4App"

    # Personal Debuggin Channels for some of the additional models implemented.
    HASHMAP_CHANNEL="hashmap";


    # Initialize Vars
    numMote=0

    def __init__(self):
        self.t = Tossim([])
        self.r = self.t.radio()

        #Create a Command Packet
        self.msg = CommandMsg()
        self.pkt = self.t.newPacket()
        self.pkt.setType(self.msg.get_amType())

    # Load a topo file and use it.
    def loadTopo(self, topoFile):
        print 'Creating Topo!'
        # Read topology file.
        topoFile = 'topo/'+topoFile
        f = open(topoFile, "r")
        self.numMote = int(f.readline());
        print 'Number of Motes', self.numMote
        for line in f:
            s = line.split()
            if s:
                print " ", s[0], " ", s[1], " ", s[2];
                self.r.add(int(s[0]), int(s[1]), float(s[2]))
                if not int(s[0]) in self.moteids:
                    self.moteids=self.moteids+[int(s[0])]
                if not int(s[1]) in self.moteids:
                    self.moteids=self.moteids+[int(s[1])]

    # Load a noise file and apply it.
    def loadNoise(self, noiseFile):
        if self.numMote == 0:
            print "Create a topo first"
            return;

        # Get and Create a Noise Model
        noiseFile = 'noise/'+noiseFile;
        noise = open(noiseFile, "r")
        for line in noise:
            str1 = line.strip()
            if str1:
                val = int(str1)
            for i in self.moteids:
                self.t.getNode(i).addNoiseTraceReading(val)

        for i in self.moteids:
            print "Creating noise model for ",i;
            self.t.getNode(i).createNoiseModel()

    def bootNode(self, nodeID):
        if self.numMote == 0:
            print "Create a topo first"
            return;
        self.t.getNode(nodeID).bootAtTime(1333*nodeID);

    def bootAll(self):
        i=0;
        for i in self.moteids:
            self.bootNode(i);

    def moteOff(self, nodeID):
        self.t.getNode(nodeID).turnOff();

    def moteOn(self, nodeID):
        self.t.getNode(nodeID).turnOn();

    def run(self, ticks):
        for i in range(ticks):
            self.t.runNextEvent()

    # Rough run time. tickPerSecond does not work.
    def runTime(self, amount):
        self.run(amount*1000)

    # Generic Command
    def sendCMD(self, ID, dest, payloadStr):
        self.msg.set_dest(dest);
        self.msg.set_id(ID);
        self.msg.setString_payload(payloadStr)

        self.pkt.setData(self.msg.data)
        self.pkt.setDestination(dest)
        self.pkt.deliver(dest, self.t.time()+5)

    def ping(self, source, dest, msg):
        self.sendCMD(self.CMD_PING, source, "{0}{1}".format(chr(dest),msg));

    def neighborDMP(self, destination):
        self.sendCMD(self.CMD_NEIGHBOR_DUMP, destination, "neighbor command");

    def routeDMP(self, destination):
        self.sendCMD(self.CMD_ROUTE_DUMP, destination, "routing command");

    def addChannel(self, channelName, out=sys.stdout):
        print('Adding Channel', channelName);
        self.t.addChannel(channelName, out);
    
    def connectClient(self, source, destination, port):
        print( "Running command")
        return self.sendCMD(self.CMD_APP_CLIENT, source, "{0}{1}".format(chr(destination),chr(port)));

    def sendTCP(self, source, socket, payload, length):
        #print("Sending TCP packet on socket %d with data %s\n" % (socket, payload))
        self.sendCMD(
            self.CMD_WRITE,
            source,
            "{0}{1}{2}".format(chr(socket), chr(length), payload)
        )

    def readTCP(self, source, socket):
        self.sendCMD(self.CMD_READ, source, "{0}".format(chr(socket)))
    
    def printSocket(self, source, socket):
        self.sendCMD(self.CMD_PRINT_SOCKET, source, "{0}".format(chr(socket)))

    def testServer(self, serverAddress, listenPort):
        return self.sendCMD(self.CMD_TEST_SERVER, serverAddress, chr(listenPort))

    def testClient(self, clientAddress, serverAddress, srcPort, destPort, transferBytes):
        return self.connectClient(clientAddress, serverAddress, destPort)

    def clientClose(self, clientAddress, serverAddress, srcPort, destPort):
        payload = "{0}{1}{2}".format(chr(serverAddress), chr(srcPort), chr(destPort))
        return self.sendCMD(self.CMD_TEST_CLOSE, clientAddress, payload)

    def pauseReceiver(self, receiverAddress, socket):
        return self.sendCMD(self.CMD_TEST_PAUSE, receiverAddress, chr(socket))

    def resumeReceiver(self, receiverAddress, socket):
        return self.sendCMD(self.CMD_TEST_RESUME, receiverAddress, chr(socket))

    def closeTCP(self, source, socket):
        self.sendCMD(self.CMD_CLOSE,source,"{0}".format(chr(socket)))

    # Project 4 echo application
    def streamServer(self, node, port):
        self.sendCMD(self.CMD_STREAM_SERVER, node, chr(port))

    def streamClient(self, node, localPort, serverNode, serverPort, tag):
        self.sendCMD(self.CMD_STREAM_CLIENT, node,
                     chr(localPort) + chr(serverNode) + chr(serverPort) + tag[0])

    def streamStart(self, node, localPort, holdOpen=0):
        self.sendCMD(self.CMD_STREAM_START, node, chr(localPort) + chr(holdOpen))

    def sockRead(self, node, fd):
        self.sendCMD(self.CMD_SOCK_READ, node, chr(fd))

def main():
    s = TestSim();
    s.runTime(10);
    s.loadTopo("long_line.topo");
    s.loadNoise("no_noise.txt");
    s.bootAll();
    s.addChannel(s.COMMAND_CHANNEL);
    s.addChannel(s.GENERAL_CHANNEL);

    s.runTime(20);
    s.ping(1, 2, "Hello, World");
    s.runTime(10);
    s.ping(1, 3, "Hi!");
    s.runTime(20);

if __name__ == '__main__':
    main()
