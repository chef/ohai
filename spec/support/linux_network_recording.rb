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

# Runs the network plugins against spec/data/plugins/linux-network/*.output.
#
# Each file holds the complete output of every command the linux/network plugin
# runs, each under a "$ command" line. They were recorded in network namespaces
# on one Ubuntu 24.04 host (kernel 6.8), running the ip, ifconfig, route and arp
# binaries of the distribution in the file's name. So the output format is that
# distribution's, while the kernel is not.
module LinuxNetworkRecording
  # @param name [String] a recording, e.g. "ppp-debian-8"
  # @return [Hash] command => output
  def recorded_commands(name)
    File.read(File.join(SPEC_PLUGIN_PATH, "linux-network", "#{name}.output"))
      .split(/^\$ (.+)\n/, -1).drop(1).each_slice(2).to_h
  end

  # @return [Mash] node data after running the linux/network and network plugins
  def node_data_from(name)
    commands = recorded_commands(name)
    ohai = Ohai::System.new
    plugin = get_plugin("linux/network", ohai)
    allow(plugin).to receive(:collect_os).and_return(:linux)
    allow(plugin).to receive(:which) { |cmd| "/sbin/ip" if cmd == "ip" && commands.key?("ip addr") }
    allow(plugin).to receive(:file_exist?).with("/proc/net/if_inet6").and_return(true)
    allow(plugin).to receive(:file_directory?).and_return(false)
    allow(plugin).to receive(:shell_out) { |cmd| mock_shell_out(0, commands.fetch(cmd), "") }
    plugin.run
    get_plugin("network", ohai).run
    ohai.data
  end
end
