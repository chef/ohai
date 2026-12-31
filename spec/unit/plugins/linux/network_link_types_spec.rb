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

describe Ohai::System, "Linux Network Plugin's link types" do
  include LinuxNetworkRecording

  def lladdrs(interface)
    interface[:addresses].select { |_, a| a["family"] == "lladdr" }.keys
  end

  %w{centos-6 debian-8 ubuntu-24.04 almalinux-10}.each do |distro|
    context "on #{distro}" do
      it "reports the encapsulation of a PPP interface" do
        interfaces = node_data_from("ppp-#{distro}")[:network][:interfaces]
        expect(interfaces["ppp0"][:encapsulation]).to eq("PPP")
        expect(interfaces["eth0"][:encapsulation]).to eq("Ethernet")
        expect(interfaces["lo"][:encapsulation]).to eq("Loopback")
      end

      it "reports the encapsulation of WireGuard and OpenVPN interfaces" do
        expect(node_data_from("wg-#{distro}")[:network][:interfaces]["wg0"][:encapsulation]).to eq("none")
        expect(node_data_from("ovpn-#{distro}")[:network][:interfaces]["tun0"][:encapsulation]).to eq("none")
      end

      it "doesn't report the endpoint of an IPv6 GRE tunnel as its MAC address" do
        interfaces = node_data_from("nbma-#{distro}")[:network][:interfaces]
        expect(interfaces["gre6"][:encapsulation]).to eq("gre6")
        expect(lladdrs(interfaces["gre6"])).to be_empty
        expect(lladdrs(interfaces["eth0"])).to eq(["52:54:00:AA:00:12"])
      end

      # 10.99.0.1 dev gre1 lladdr 203.0.113.50 PERMANENT
      it "reports the whole endpoint of a neighbor on a multipoint GRE tunnel" do
        gre1 = node_data_from("nbma-#{distro}")[:network][:interfaces]["gre1"]
        expect(gre1[:encapsulation]).to eq("gre")
        expect(gre1[:arp]).to eq("10.99.0.1" => "203.0.113.50")
      end
    end
  end
end
