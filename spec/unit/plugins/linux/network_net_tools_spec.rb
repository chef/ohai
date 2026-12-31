#
# Copyright:: Copyright (c) 2009-2026 Progress Software Corporation and/or its subsidiaries or affiliates. All Rights Reserved.
# Copyright:: Copyright (c) 2026 Tim Smith
# License:: Apache License, Version 2.0
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#

require "spec_helper"
require "spec/support/linux_network_recording"

# Hosts and containers with net-tools but no iproute2
describe Ohai::System, "Linux Network Plugin with net-tools" do
  include LinuxNetworkRecording

  # unspec 00-00-00-00-00-00-00-00-00-00-00-00-00-00-00-00  txqueuelen 1000  (UNSPEC)
  %w{centos-7 debian-9 ubuntu-18.04 ubuntu-24.04 almalinux-10 debian-13}.each do |distro|
    it "reports a WireGuard interface without a MAC address on #{distro}" do
      data = node_data_from("net-tools-wg-#{distro}")
      wg0 = data[:network][:interfaces]["wg0"]
      expect(wg0[:encapsulation]).to eq("UNSPEC")
      expect(wg0[:flags]).to include("POINTOPOINT", "NOARP")
      expect(wg0[:addresses].keys).to contain_exactly("10.66.0.2", "2001:db8:66::2")
      expect(data[:counters][:network][:interfaces]["wg0"][:tx]["queuelen"]).to eq("1000")
    end
  end

  # net-tools 1.60 on the first three, 2.x on the others, whose output differs
  %w{centos-6 debian-8 ubuntu-16.04 centos-7 debian-9 ubuntu-18.04 ubuntu-24.04 almalinux-10 debian-13}.each do |distro|
    context "on #{distro}" do
      it "reports bonded, VLAN and bridge interfaces" do
        data = node_data_from("net-tools-bond-#{distro}")
        interfaces = data[:network][:interfaces]
        expect(interfaces.keys).to contain_exactly("lo", "eth0", "eth1", "bond0", "bond0.100", "bond0.300", "vlan200", "br0")
        expect(interfaces["bond0"][:flags]).to eq(%w{UP BROADCAST RUNNING MASTER MULTICAST})
        expect(interfaces["bond0"]).to include("type" => "bond", "number" => "0", "mtu" => "1500", "encapsulation" => "Ethernet")
        expect(interfaces["lo"][:encapsulation]).to eq("Loopback")
        expect(interfaces["br0"][:addresses]["198.51.100.10"]).to eq("family" => "inet", "netmask" => "255.255.255.0", "broadcast" => "198.51.100.255")
        expect(interfaces["bond0.100"][:addresses]["2001:db8:64::10"]).to eq("family" => "inet6", "prefixlen" => "64", "scope" => "Global")
        expect(interfaces["lo"][:addresses]["::1"]).to eq("family" => "inet6", "prefixlen" => "128", "scope" => "Node")
      end

      it "sets the default route and addresses" do
        data = node_data_from("net-tools-bond-#{distro}")
        expect(data[:network][:default_interface]).to eq("bond0.100")
        expect(data[:network][:default_gateway]).to eq("192.0.2.1")
        expect(data[:ipaddress]).to eq("192.0.2.10")
        expect(data[:ip6address]).to eq("2001:db8:64::10")
        expect(data[:macaddress]).to match(/\A52:54:00:AA:00:01\z/i)
      end

      it "reports the interface counters" do
        counters = node_data_from("net-tools-bond-#{distro}")[:counters][:network][:interfaces]["bond0.100"]
        expect(counters[:rx].keys).to contain_exactly("packets", "bytes", "errors", "drop", "overrun", "frame")
        expect(counters[:tx].keys).to contain_exactly("packets", "bytes", "errors", "drop", "overrun", "carrier", "collisions", "queuelen")
        expect(counters[:tx].values).to all(match(/\A\d+\z/))
        expect(counters[:tx]["bytes"].to_i).to be > 0
      end

      it "reports a PPP interface and its peer" do
        data = node_data_from("net-tools-ppp-#{distro}")
        ppp0 = data[:network][:interfaces]["ppp0"]
        expect(ppp0[:encapsulation]).to eq("PPP")
        expect(ppp0[:peer]).to eq("203.0.113.1")
        expect(ppp0[:addresses]["203.0.113.77"]).to include("family" => "inet", "netmask" => "255.255.255.255")
        expect(data[:network][:default_interface]).to eq("ppp0")
        expect(data[:ipaddress]).to eq("203.0.113.77")
      end

      it "reports the address of an alias" do
        interfaces = node_data_from("net-tools-mpath-#{distro}")[:network][:interfaces]
        expect(interfaces["eth0:1"][:addresses]).to include("203.0.113.23")
        expect(interfaces["eth0"][:addresses]).to include("192.0.2.23")
        expect(interfaces["eth0"][:addresses]).not_to include("203.0.113.23")
      end

      it "reports the interfaces of a host without a default route" do
        data = node_data_from("net-tools-noroute-#{distro}")
        expect(data[:network]).not_to include(:default_interface)
        expect(data[:network][:interfaces].keys).to contain_exactly("lo", "eth0")
        expect(data[:ipaddress]).to eq("192.0.2.41")
      end
    end
  end
end
