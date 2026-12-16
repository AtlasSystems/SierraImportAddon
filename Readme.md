# Sierra API Server Addon

This addon imports ILS data from Sierra's Items API for transactions that are in the specified data import queue. The transaction will be routed to one of 2 queues, depending on the success of the data import.

## Changelog

- `v1.4.0`
  - The addon now checks every item on a bib. Sierra returns items 50 at a time, and previous versions checked only the first 50, so boxes after them were never found.
  - Volume matching now ignores capitalization. For example, "Box 166" on the transaction matches "box 166" in Sierra.
  - Bib IDs that end in Sierra's check digit now work, for example `b217591498` for record 21759149. If the last digit is a valid check digit, the addon searches with every digit first. If Sierra has no items for that number and no bib with that number, the addon searches again without the last digit. A record number whose last digit only looks like a check digit is therefore never matched to a different bib. Checking for the bib needs an API key that can read bibs. If the key can't, the addon logs a warning and searches without the last digit.
  - If a request to the Sierra Items API fails, the transaction now goes to the error queue with a note that says the request failed. Previous versions added the note "No Sierra records were returned" instead.

- `v1.3.0`
  - Added option to import the matched Sierra item's location into a configurable Transaction field via the new `LocationDestinationField` and `LocationValueType` settings.
  - Fixed a typo in the `VolumeSourceFieldRegularExpression` guard that prevented the configured regex from ever being applied. Sites with a non-empty regex (including the shipped default) will now see the regex used during volume matching.
  - Hardened regex-based volume parsing: the regex is now skipped when the source field is nil or blank, the original field value is preserved when the regex finds no match, and zero-width regex matches no longer overwrite the volume with an empty string.
  - Redacted `ClientKey`, `ClientSecret`, and Sierra API access tokens from the addon's log output. These values were previously written to the log at the DEBUG level on every timer tick.

- `v1.1.0`
  - Added ability to parse volume information via regular expressions.
  - Added exact matching options on volume information.
  - Added option to not replace volume destination field if field is already filled.
  - Removed unused functionality related to the query endpoint of the Sierra API.

## Settings

### RequestMonitorQueue

The queue that the addon will monitor for transactions that need ILS data automatically imported from Sierra. The value of this setting is required.

*Default*: `Awaiting ILS Data Import`

### SuccessRouteQueue

The queue that the addon will route requests to after successfully importing ILS data from Sierra. The value of this setting is required.

*Default*: `Awaiting Request Processing`

### ErrorRouteQueue

The queue that the addon will route requests to if errors are encountered while importing ILS data from Sierra. The value of this setting is required.

*Default*: `Awaiting Manual Data Import`


### SierraApiUrl

Base URL for the Sierra API. The value of this setting is required.

### ClientKey

Client Key used for authorization for the Sierra API. The value of this setting is required. The key needs permission to read items. Permission to read bibs is also recommended, so the addon can safely handle BibIDs that end in a check digit.

### ClientSecret

Client Secret used for authorization for the Sierra API. The value of this setting is required.

### UserAgent

Specifies the User-Agent that is sent to Sierra with API requests. The value of this setting is optional.


### BibIdSourceField

Specifies the transaction field that contains the Sierra record's BibID. This setting will be used along with the VolumeSourceField setting to gather item data from Sierra's item API. The value of this setting is required and must match the name of a column from the Transactions table.

*Default*: `ItemNumber`

### VolumeSourceField

Specifies the transaction field that contains the Sierra record's Volume. This setting will be used along with the BibIdSourceField setting to gather item data from Sierra's item API. The transaction field specified in this setting may contain additional information that is not related to the item's volume. The value of this setting is required and must match the name of a column from the Transactions table.

*Default*: `CallNumber`

### CleanUpVolumeSourceField

Specifies whether or not the Transaction's volume information should be removed from the specified VolumeSourceField. This is to help clean up transaction data in the event that the volume information was scraped from a webpage, where the volume information is conjoined with other data. The value of this setting is required and must be either "true" or "false".

*Default*: `false`

### VolumeDestinationField

Specifies the transaction field where the volume information for the transaction should be stored. The value of this setting is optional. If specified, the value of this setting must match the name of a column from the Transactions table.

*Default*: `ItemVolume`

### BarcodeDestinationField

Specifies the transaction field where gathered barcode information should be stored. The value of this setting is optional. If specified, the value of this setting must match the name of a column from the Transactions table.

*Default*: `ItemEdition`

### ReplaceVolumeWhenNotNull

Determines if the Transaction field specified by the `VolumeDestinationField` setting is changed in cases where the field already has a value.

*Default*: `true`

### ExactSearch

Determines how the addon compares volume information between the Transaction record and the record(s) from the Sierra API. If this is set to true, the addon will perform an exact comparison between the 2 volume fields. If set to false, the addon will search for the volume information from the Sierra API, within the volume information from the Transaction record.

*Default*: `false`

### VolumeSourceFieldRegularExpression

A regular expression for parsing the volume from the field specified in the VolumeSourceField setting. The matched result will be used instead of the value from the VolumeSourceField, whenever volume information is compared. If this is set to blank, the actual value from the VolumeSourceField will be used.

*EXAMPLE*: `([B,b]ox\s*\d+)` will parse all box numbers only

### LocationDestinationField

Specifies the transaction field where the matched Sierra item's location information should be stored. The value of this setting is optional. If specified, the value of this setting must match the name of a column from the Transactions table. If left blank, no location information will be written.

*Default*: `SubLocation`

### LocationValueType

Determines which property of the Sierra item's location is written to the `LocationDestinationField`. Set to `name` to use the location's display name or `code` to use the location's code. Any value other than `code` is treated as `name`. If the Sierra response does not contain location data, the destination field is left unchanged and a warning is logged (the transaction is still routed to the success queue).

*Default*: `name`

## Workflow Summary

The addon watches the transaction queue specified by the RequestMonitorQueue addon setting. When the addon detects that there are transactions present in the queue, it will grab bibId and volume information from the transaction. Using the bibId and volume information, the addon will attempt to download information regarding a single item using Sierra's API. If exactly one item is found, the item's information will be added to the transaction, which will then be routed to the specified success queue. If anything does not occur as expected during this process, a note will be added to the transaction, and it will be placed into the specified error queue.

## Error Handling

All error cases add a note to the transaction and then route the transaction to the specified error queue. From that queue, staff should be able to

1. process the request as normal,
2. manually fix the record and then route it back into monitor queue, or
3. manually adjust the addon's settings and then route affected transactions back into the monitor queue.

## Error Cases

The addon will route transactions into the error queue for any of the following reasons.

- BibID was not present in the specified fields of the transaction
- The connection to Sierra's API failed
- The API request failed
- The API request returned 0 matching results
- The API request returned more than 1 matching result
- The bib has more than 5,000 items in Sierra, and the addon found fewer than 2 matching items in the first 5,000