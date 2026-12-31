#
# Author:: Nate Walck (<nate.walck@gmail.com>)
# Copyright:: Copyright (c) 2016-present Facebook, Inc.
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
require "plist"
require_relative "hardware_system_profiler_output"

describe Ohai::System, "Darwin hardware plugin", :unix_only do
  let(:plugin) { get_plugin("darwin/hardware") }

  before do
    allow(plugin).to receive(:collect_os).and_return(:darwin)
    # Make sure it always runs correct commands and mock the data as it calls them
    # One system_profiler run returns every requested data type in one array
    combined = %w{HARDWARE STORAGE POWER}.flat_map do |name|
      Plist.parse_xml(HardwareSystemProfilerOutput.const_get(name))
    end
    allow(plugin).to receive(:shell_out).with(
      "system_profiler SPHardwareDataType SPStorageDataType SPPowerDataType -xml"
    ).and_return(
      mock_shell_out(0, combined.to_plist, "")
    )

    # set by the platform and kernel plugins
    plugin[:platform_version] = "10.12"
    plugin[:platform_build] = "16A239j"
    plugin[:kernel] = Mash.new(machine: "x86_64")
  end

  it "runs system_profiler once for all data types" do
    plugin.run
    expect(plugin).to have_received(:shell_out).with(/\Asystem_profiler /).once
  end

  it "parses hardware data correctly" do
    plugin.run
    expect(plugin["hardware"]["SMC_version_system"]).to eq("2.16f68")
    expect(plugin["hardware"]["boot_rom_version"]).to eq("MBP111.0138.B17")
    expect(plugin["hardware"]["cpu_type"]).to eq("Intel Core i7")
    expect(plugin["hardware"]["current_processor_speed"]).to eq("3 GHz")
    expect(plugin["hardware"]["l2_cache_core"]).to eq("256 KB")
    expect(plugin["hardware"]["l3_cache"]).to eq("4 MB")
    expect(plugin["hardware"]["machine_model"]).to eq("MacBookPro11,1")
    expect(plugin["hardware"]["machine_name"]).to eq("MacBook Pro")
    expect(plugin["hardware"]["number_processors"]).to eq(2)
    expect(plugin["hardware"]["packages"]).to eq(1)
    expect(plugin["hardware"]["physical_memory"]).to eq("16 GB")
    expect(plugin["hardware"]["platform_UUID"]).to eq("F1A4AE0F-84A8-45D8-83C7-F3F904464FC5")
    expect(plugin["hardware"]["serial_number"]).to eq("ABCDEFG12345")
  end

  it "reports the platform and kernel data" do
    plugin.run
    expect(plugin["hardware"]["operating_system"]).to eq("Mac OS X")
    expect(plugin["hardware"]["operating_system_version"]).to eq("10.12")
    expect(plugin["hardware"]["build_version"]).to eq("16A239j")
    expect(plugin["hardware"]["architecture"]).to eq("x86_64")
  end

  it "names the operating system macOS from macOS 11 on" do
    plugin[:platform_version] = "26.1"
    plugin.run
    expect(plugin["hardware"]["operating_system"]).to eq("macOS")
    expect(plugin["hardware"]["operating_system_version"]).to eq("26.1")
  end

  it "does not run sw_vers or uname" do
    plugin.run
    expect(plugin).not_to have_received(:shell_out).with("sw_vers")
    expect(plugin).not_to have_received(:shell_out).with("uname -m")
  end

  it "parses storage data correctly" do
    plugin.run
    expect(plugin["hardware"]["storage"][0]["name"]).to eq("Macintosh HD")
    expect(plugin["hardware"]["storage"][0]["bsd_name"]).to eq("disk1")
    expect(plugin["hardware"]["storage"][0]["capacity"]).to eq(249661751296)
    expect(plugin["hardware"]["storage"][0]["drive_type"]).to eq("ssd")
    expect(plugin["hardware"]["storage"][0]["smart_status"]).to eq("Verified")
    expect(plugin["hardware"]["storage"][0]["partitions"]).to eq(1)
  end

  it "parses storage data correctly" do
    plugin.run
    expect(plugin["hardware"]["battery"]["current_capacity"]).to eq(5841)
    expect(plugin["hardware"]["battery"]["max_capacity"]).to eq(5841)
    expect(plugin["hardware"]["battery"]["fully_charged"]).to eq(true)
    expect(plugin["hardware"]["battery"]["is_charging"]).to eq(false)
    expect(plugin["hardware"]["battery"]["charge_cycle_count"]).to eq(201)
    expect(plugin["hardware"]["battery"]["health"]).to eq("Good")
    expect(plugin["hardware"]["battery"]["serial"]).to eq("D123456789ABCDEFG")
    expect(plugin["hardware"]["battery"]["remaining"]).to eq(100)
  end

  context "on an Apple Silicon laptop" do
    # SPPowerDataType battery entry recorded on an M4 Pro MacBook Pro running
    # macOS 27.2 (serial number replaced)
    let(:power) do
      [{ "_dataType" => "SPPowerDataType", "_items" => [{
        "_name" => "spbattery_information",
        "sppower_battery_charge_info" => {
          "sppower_battery_at_warn_level" => "FALSE",
          "sppower_battery_fully_charged" => "TRUE",
          "sppower_battery_is_charging" => "FALSE",
          "sppower_battery_state_of_charge" => 100,
        },
        "sppower_battery_health_info" => {
          "sppower_battery_cycle_count" => 351,
          "sppower_battery_health" => "Good",
          "sppower_battery_health_maximum_capacity" => "90%",
        },
        "sppower_battery_model_info" => {
          "sppower_battery_device_name" => "bq40z651",
          "sppower_battery_serial_number" => "D123456789ABCDEFG",
        },
      }] }]
    end

    before do
      combined = %w{HARDWARE STORAGE}.flat_map do |name|
        Plist.parse_xml(HardwareSystemProfilerOutput.const_get(name))
      end + power
      allow(plugin).to receive(:shell_out).with(
        "system_profiler SPHardwareDataType SPStorageDataType SPPowerDataType -xml"
      ).and_return(mock_shell_out(0, combined.to_plist, ""))
    end

    it "reports the battery from its state of charge" do
      plugin.run
      battery = plugin["hardware"]["battery"]
      expect(battery["remaining"]).to eq(100)
      expect(battery["current_capacity"]).to be_nil
      expect(battery["max_capacity"]).to be_nil
      expect(battery["health_maximum_capacity"]).to eq("90%")
      expect(battery["charge_cycle_count"]).to eq(351)
      expect(battery["health"]).to eq("Good")
      expect(battery["fully_charged"]).to eq(true)
      expect(battery["is_charging"]).to eq(false)
      expect(battery["serial"]).to eq("D123456789ABCDEFG")
    end
  end

  context "when system_profiler fails" do
    let(:command) { "system_profiler SPHardwareDataType SPStorageDataType SPPowerDataType -xml" }

    # recorded on macOS 27.3 (serial number and UUID replaced)
    let(:ioreg) do
      <<~IOREG
        +-o J614sAP  <class IOPlatformExpertDevice, id 0x100000268, registered, matched, active, busy 0 (6612 ms), retain 42>
            {
              "IOPlatformSerialNumber" = "ABCDEFG12345"
              "model" = <"Mac16,8">
              "IOPlatformUUID" = "F1A4AE0F-84A8-45D8-83C7-F3F904464FC5"
            }
      IOREG
    end

    before do
      allow(plugin).to receive(:shell_out).with("ioreg -rd1 -c IOPlatformExpertDevice").and_return(mock_shell_out(0, ioreg, ""))
      allow(plugin.logger).to receive(:warn)
    end

    shared_examples "ioreg fallback" do
      it "identifies the Mac from ioreg" do
        plugin.run
        expect(plugin["hardware"]["machine_model"]).to eq("Mac16,8")
        expect(plugin["hardware"]["serial_number"]).to eq("ABCDEFG12345")
        expect(plugin["hardware"]["platform_UUID"]).to eq("F1A4AE0F-84A8-45D8-83C7-F3F904464FC5")
      end

      it "keeps the platform and kernel data" do
        plugin.run
        expect(plugin["hardware"]["operating_system_version"]).to eq("10.12")
        expect(plugin["hardware"]["architecture"]).to eq("x86_64")
      end

      it "leaves out the storage and battery data it doesn't have" do
        plugin.run
        expect(plugin["hardware"]).not_to have_key("storage")
        expect(plugin["hardware"]).not_to have_key("battery")
      end

      it "warns" do
        plugin.run
        expect(plugin.logger).to have_received(:warn).with(/system_profiler returned no hardware data/)
      end
    end

    context "with a timeout" do
      before { allow(plugin).to receive(:shell_out).with(command).and_raise(Ohai::Exceptions::Exec) }

      include_examples "ioreg fallback"
    end

    context "with no output" do
      before { allow(plugin).to receive(:shell_out).with(command).and_return(mock_shell_out(1, "", "")) }

      include_examples "ioreg fallback"

      it "completes the run when ioreg fails too" do
        allow(plugin).to receive(:shell_out).with("ioreg -rd1 -c IOPlatformExpertDevice").and_raise(Ohai::Exceptions::Exec)
        plugin.run
        expect(plugin["hardware"]).not_to have_key("serial_number")
        expect(plugin["hardware"]["operating_system_version"]).to eq("10.12")
      end
    end
  end

  it "does not run ioreg when system_profiler works" do
    plugin.run
    expect(plugin).not_to have_received(:shell_out).with(/ioreg/)
  end
end
