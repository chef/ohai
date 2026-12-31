# frozen_string_literal: true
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

Ohai.plugin(:Hardware) do
  provides "hardware"
  depends "platform", "kernel"

  # Query several data types from one system_profiler process. Each run has
  # a fixed startup cost of a few hundred milliseconds, so one call for all
  # of them is much faster than one call per type.
  #
  # @return [Hash] the "_items" of each data type, keyed by data type. Empty
  #   if system_profiler failed or timed out.
  def system_profiler(*datatypes)
    sp_std = shell_out("system_profiler #{datatypes.join(" ")} -xml")
    (Plist.parse_xml(sp_std.stdout) || []).to_h { |entry| [entry["_dataType"], entry["_items"]] }
  rescue Ohai::Exceptions::Exec
    {}
  end

  # The values other plugins identify the Mac by, under system_profiler's
  # names, read from the I/O Registry without system_profiler
  # @return [Hash]
  def platform_expert_items
    ioreg = shell_out("ioreg -rd1 -c IOPlatformExpertDevice").stdout
    {
      "machine_model" => ioreg[/"model" = <"([^"]+)">/, 1],
      "serial_number" => ioreg[/"IOPlatformSerialNumber" = "([^"]+)"/, 1],
      "platform_UUID" => ioreg[/"IOPlatformUUID" = "([^"]+)"/, 1],
    }.compact
  rescue Ohai::Exceptions::Exec
    {}
  end

  collect_data(:darwin) do
    unless hardware
      hardware Mash.new
    else
      logger.trace("Plugin Hardware: namespace already exists")
      next
    end

    require "plist"

    profile = system_profiler("SPHardwareDataType", "SPStorageDataType", "SPPowerDataType")

    hw_items = profile["SPHardwareDataType"]&.first
    unless hw_items
      logger.warn("Plugin Hardware: system_profiler returned no hardware data. Only collecting the model, serial number and UUID from ioreg")
      hw_items = platform_expert_items
    end
    hw_items.delete("_name")
    hardware.merge!(hw_items)

    # the platform plugin already ran sw_vers. Its ProductName is "macOS"
    # from macOS 11 on and "Mac OS X" before.
    if platform_version
      hardware["operating_system"] = platform_version.to_i >= 11 ? "macOS" : "Mac OS X"
      hardware["operating_system_version"] = platform_version
    end
    hardware["build_version"] = platform_build if platform_build

    # the kernel plugin already read uname
    hardware["architecture"] = kernel[:machine] if kernel

    # Storage queries
    storage = []
    drives = profile["SPStorageDataType"]
    drives&.each do |drive_entry|
      drive = Mash.new
      drive[:name] = drive_entry["_name"]
      drive[:bsd_name] = drive_entry["bsd_name"]
      drive[:capacity] = drive_entry["size_in_bytes"]
      if drive_entry.key?("com.apple.corestorage.pv")
        drive[:drive_type] = drive_entry["com.apple.corestorage.pv"][0]["medium_type"]
        drive[:smart_status] = drive_entry["com.apple.corestorage.pv"][0]["smart_status"]
        drive[:partitions] = drive_entry["com.apple.corestorage.pv"].count
      end
      storage << drive
    end

    hardware["storage"] = storage if drives

    # Battery queries
    power_entries = profile["SPPowerDataType"]
    battery = Mash.new
    power_entries&.each do |entry|
      if entry.value?("spbattery_information")
        charge = entry["sppower_battery_charge_info"]
        health = entry["sppower_battery_health_info"]
        battery[:current_capacity] = charge["sppower_battery_current_capacity"]
        battery[:max_capacity] = charge["sppower_battery_max_capacity"]
        battery[:fully_charged] = charge["sppower_battery_fully_charged"].eql?("TRUE")
        battery[:is_charging] = charge["sppower_battery_is_charging"].eql?("TRUE")
        battery[:charge_cycle_count] = health["sppower_battery_cycle_count"]
        battery[:health] = health["sppower_battery_health"]
        battery[:serial] = entry["sppower_battery_model_info"]["sppower_battery_serial_number"]
        battery[:health_maximum_capacity] = health["sppower_battery_health_maximum_capacity"] if health.key?("sppower_battery_health_maximum_capacity")
        # Apple Silicon reports the charge as a percentage and no capacities
        if charge.key?("sppower_battery_state_of_charge")
          battery[:remaining] = charge["sppower_battery_state_of_charge"].to_i
        elsif battery[:max_capacity].to_f > 0
          battery[:remaining] = (battery[:current_capacity].to_f / battery[:max_capacity].to_f * 100).to_i
        end
      end
    end
    hardware[:battery] = battery if power_entries
  end
end
