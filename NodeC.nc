/**
 * ANDES Lab - University of California, Merced
 * This class provides the basic functions of a network node.
 *
 * @author UCM ANDES Lab
 * @date   2013/09/03
 *
 */

#include <Timer.h>
#include "includes/CommandMsg.h"
#include "includes/packet.h"

configuration NodeC{
}
implementation {
    components MainC;
    components Node;
    components new AMReceiverC(AM_PACK) as GeneralReceive;

    Node -> MainC.Boot;

    Node.Receive -> GeneralReceive;

    components ActiveMessageC;
    Node.AMControl -> ActiveMessageC;

    components new SimpleSendC(AM_PACK);
    Node.Sender -> SimpleSendC;

    components CommandHandlerC;
    Node.CommandHandler -> CommandHandlerC;

    components new TimerMilliC();
    Node.LoopTimer -> TimerMilliC;
    Node.TCPTimer -> TimerMilliC;

    components StringToolsC;
    Node.StringTools -> StringToolsC;

    components PacketToolsC;
    Node.PacketTools -> PacketToolsC;

    components NeighborsC;
    Node.Neighbors -> NeighborsC;

    components PacketCacheC;
    Node.PacketCache -> PacketCacheC;

    components RoutingC;
    Node.Routing -> RoutingC;

    components DistanceVectorC;
    Node.DistanceVector -> DistanceVectorC;
    DistanceVectorC.Neighbors -> NeighborsC;
    DistanceVectorC.Routing -> RoutingC;

    components TransportC;
    Node.Transport -> TransportC;

    components InputBufferC;
    Node.InputBuffer -> InputBufferC;

    components ConsumerC;
    Node.Consumer -> ConsumerC;

    components StreamAppC;
    Node.StreamApp -> StreamAppC;
}
