import networkx as nx
from typing import Dict, Any


def build_network_graph(topology_data: Dict[str, Any]) -> nx.DiGraph:
    """
    Converts network topology data (nodes, interfaces, cables) into a NetworkX DiGraph.

    Node attributes:
        - name: str
        - type: str (e.g., 'router', 'switch', 'host')
        - model: str
        - interfaces: dict mapping interface_id/name -> interface details (ip, mac, vlan, acls)

    Edge attributes:
        - cableType: str (e.g., 'ethernet', 'fiber', 'serial')
        - bandwidth: float (Mbps/Gbps)
        - from_interface: str
        - to_interface: str
        - weight: float (for path calculations)
    """
    G = nx.DiGraph()

    nodes_data = topology_data.get("nodes", [])
    if isinstance(nodes_data, dict):
        nodes_data = list(nodes_data.values())

    for node in nodes_data:
        node_id = str(node.get("id") or node.get("name") or node.get("nodeId"))
        if not node_id:
            continue

        raw_interfaces = node.get("interfaces", [])
        interfaces_dict = {}

        if isinstance(raw_interfaces, list):
            for iface in raw_interfaces:
                iface_id = str(iface.get("id") or iface.get("name") or iface.get("port", ""))
                interfaces_dict[iface_id] = {
                    "ip": iface.get("ip") or iface.get("ipAddress", ""),
                    "subnet": iface.get("subnet") or iface.get("subnetMask", ""),
                    "mac": iface.get("mac") or iface.get("macAddress", ""),
                    "vlan": iface.get("vlan") or iface.get("vlanId"),
                    "acls": iface.get("acls") or iface.get("aclRules", []),
                    "status": iface.get("status", "up"),
                }
        elif isinstance(raw_interfaces, dict):
            interfaces_dict = raw_interfaces

        G.add_node(
            node_id,
            name=node.get("name", node_id),
            type=node.get("type", "generic").lower(),
            model=node.get("model", "standard"),
            interfaces=interfaces_dict,
            ospf_enabled=node.get("ospf_enabled", False) or node.get("ospfEnabled", False),
        )

    cables_data = topology_data.get("cables") or topology_data.get("links") or topology_data.get("edges") or []
    if isinstance(cables_data, dict):
        cables_data = list(cables_data.values())

    for cable in cables_data:
        from_node = str(cable.get("fromNode") or cable.get("source") or cable.get("sourceNode", ""))
        to_node = str(cable.get("toNode") or cable.get("target") or cable.get("targetNode", ""))

        if not from_node or not to_node or not G.has_node(from_node) or not G.has_node(to_node):
            continue

        cable_type = cable.get("cableType") or cable.get("type", "copper")
        bandwidth = float(cable.get("bandwidth", 1000.0))
        weight = float(cable.get("cost") or cable.get("weight") or (10000.0 / max(bandwidth, 1.0)))

        from_iface = str(cable.get("fromInterface") or cable.get("sourceInterface", ""))
        to_iface = str(cable.get("toInterface") or cable.get("targetInterface", ""))

        # Add bidirectional edges for physical cabling
        G.add_edge(
            from_node,
            to_node,
            cableType=cable_type,
            bandwidth=bandwidth,
            weight=weight,
            from_interface=from_iface,
            to_interface=to_iface,
        )
        G.add_edge(
            to_node,
            from_node,
            cableType=cable_type,
            bandwidth=bandwidth,
            weight=weight,
            from_interface=to_iface,
            to_interface=from_iface,
        )

    return G
