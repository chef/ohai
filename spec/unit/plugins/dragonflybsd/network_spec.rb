# frozen_string_literal: true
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

describe Ohai::System, "DragonFly BSD Network Plugin" do
  let(:plugin) { get_plugin("dragonflybsd/network") }

  before do
    allow(plugin).to receive(:collect_os).and_return(:dragonflybsd)
    ["route -n get default", "arp -an", "netstat -ibdn"].each do |command|
      allow(plugin).to receive(:shell_out).with(command).and_return(mock_shell_out(0, "", ""))
    end
  end

  {
    "lo0" => %w{lo 0},
    "em0" => %w{em 0},
    "vlan10" => %w{vlan 10},
    "tap100" => %w{tap 100},
  }.each do |name, (type, number)|
    it "splits #{name} into type #{type} and number #{number}" do
      ifconfig = "#{name}: flags=8843<UP,BROADCAST,RUNNING,SIMPLEX,MULTICAST> mtu 1500\n"
      allow(plugin).to receive(:shell_out).with(/ifconfig -a$/).and_return(mock_shell_out(0, ifconfig, ""))
      plugin.run
      expect(plugin["network"]["interfaces"][name]["type"]).to eq(type)
      expect(plugin["network"]["interfaces"][name]["number"]).to eq(number)
    end
  end
end
