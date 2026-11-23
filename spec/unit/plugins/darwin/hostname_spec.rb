#
# Author:: Adam Jacob (<adam@chef.io>)
# Copyright:: Copyright (c) 2009-2026 Progress Software Corporation and/or its subsidiaries or affiliates. All Rights Reserved.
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

describe Ohai::System, "Darwin hostname plugin" do
  before do
    @plugin = get_plugin("hostname")
    allow(@plugin).to receive(:collect_os).and_return(:darwin)
    allow(@plugin).to receive(:shell_out).with("hostname").and_return(mock_shell_out(0, "katie.local", ""))
    allow(@plugin).to receive(:resolve_fqdn).and_return("katie.bethell")
  end

  it "sets hostname to machinename up to the first dot, without running hostname -s" do
    expect(@plugin).not_to receive(:shell_out).with("hostname -s")
    @plugin.run
    expect(@plugin[:hostname]).to eq("katie")
  end

  it_should_check_from("linux::hostname", "machinename", "hostname", "katie.local")

  it "uses #resolve_fqdn to find the fqdn" do
    @plugin.run
    expect(@plugin[:fqdn]).to eq("katie.bethell")
  end

  it "sets the domain to everything after the first dot of the fqdn" do
    @plugin.run
    expect(@plugin[:domain]).to eq("bethell")
  end

  context "when DNS answers in lowercase" do
    # macOS names the host from its ComputerName, keeping its case, while the
    # local resolver returns the canonical name in lowercase
    before do
      allow(@plugin).to receive(:resolve_fqdn).and_call_original
      allow(@plugin).to receive(:shell_out).with("hostname -s").and_return(mock_shell_out(0, "Build-Mac\n", ""))
      allow(@plugin).to receive(:shell_out).with("hostname").and_return(mock_shell_out(0, "Build-Mac.example.test\n", ""))
      allow(@plugin).to receive(:canonicalize_hostname).with("Build-Mac.example.test").and_return("build-mac.example.test")
    end

    it "keeps the machine's case in the fqdn" do
      @plugin.run
      expect(@plugin[:fqdn]).to eq("Build-Mac.example.test")
      expect(@plugin[:domain]).to eq("example.test")
    end
  end
end
