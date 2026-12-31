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

describe Ohai::System, "Linux Network Plugin's interface flags" do
  include LinuxNetworkRecording

  %w{centos-6 debian-8 ubuntu-24.04 almalinux-10}.each do |distro|
    # ppp0: <POINTOPOINT,MULTICAST,NOARP,UP,LOWER_UP>
    it "reports the POINTOPOINT flag of a PPP interface on #{distro}" do
      ppp0 = node_data_from("ppp-#{distro}")[:network][:interfaces]["ppp0"]
      expect(ppp0[:flags]).to eq(%w{POINTOPOINT MULTICAST NOARP UP LOWER_UP})
    end

    # gre0: <NOARP>
    it "reports an interface's only flag on #{distro}" do
      expect(node_data_from("sit0-#{distro}")[:network][:interfaces]["gre0"][:flags]).to eq(%w{NOARP})
    end

    # UPLINK0: <BROADCAST,NOARP>
    # MASTER1: <BROADCAST,NOARP>
    it "doesn't take flags from an interface's name on #{distro}" do
      interfaces = node_data_from("names-#{distro}")[:network][:interfaces]
      expect(interfaces["UPLINK0"][:flags]).to eq(%w{BROADCAST NOARP})
      expect(interfaces["MASTER1"][:flags]).to eq(%w{BROADCAST NOARP})
    end
  end

  %w{centos-6 debian-8}.each do |distro|
    it "reports the POINTOPOINT flag from ifconfig on #{distro}" do
      ppp0 = node_data_from("net-tools-ppp-#{distro}")[:network][:interfaces]["ppp0"]
      expect(ppp0[:flags]).to eq(%w{UP POINTOPOINT RUNNING NOARP MULTICAST})
    end
  end
end
