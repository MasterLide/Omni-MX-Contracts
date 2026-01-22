// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/governance/extensions/GovernorSettingsUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/governance/extensions/GovernorStorageUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/governance/extensions/GovernorVotesQuorumFractionUpgradeable.sol";
import "@openzeppelin/contracts/utils/structs/Checkpoints.sol";
import "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import "@openzeppelin/contracts/utils/Strings.sol";
import "@openzeppelin/contracts/governance/IGovernor.sol";
import "@openzeppelin/contracts/governance/utils/IVotes.sol";
import "@openzeppelin/contracts-upgradeable/governance/GovernorUpgradeable.sol";

interface IVirtualDAO {
    function initialize(
        string memory name,
        IVotes token,
        uint256 threshold,
        uint32 votingPeriod_
    ) external;

    function proposalCount() external view returns (uint256);

    function scoreOf(address account) external view returns (uint256);

    function totalScore() external view returns (uint256);

    function getPastScore(
        address account,
        uint256 timepoint
    ) external view returns (uint256);
}

contract VirtualDAO is
    IVirtualDAO,
    GovernorSettingsUpgradeable,
    
    GovernorStorageUpgradeable,
    GovernorVotesUpgradeable,
    GovernorVotesQuorumFractionUpgradeable
{
    using Checkpoints for Checkpoints.Trace208;

    enum VoteType {
        Against,
        For,
        Abstain,
        Deliberate
    }

    struct ProposalVote {
        uint256 againstVotes;
        uint256 forVotes;
        uint256 abstainVotes;
        mapping(address voter => bool) hasVoted;
    }

    mapping(uint256 proposalId => ProposalVote) private _proposalVotes;
    mapping(address => Checkpoints.Trace208) private _scores;
    mapping(uint256 => uint256) private _proposalMaturities;

    error ERC5805FutureLookup(uint256 timepoint, uint48 clock);

    uint256 private _totalScore;

    function __GovernorCountingSimple_init() internal onlyInitializing {}

    // solhint-disable-next-line func-name-mixedcase
    function COUNTING_MODE()
        public
        pure
        virtual
        override
        returns (string memory)
    {
        return "support=bravo&quorum=for,abstain";
    }

    constructor() {
        //_disableInitializers();
    }

    function initialize(
        string memory name,
        IVotes token,
        uint256 threshold,
        uint32 votingPeriod_
    ) external initializer {
        __Governor_init(name);
        __GovernorSettings_init(0, votingPeriod_, threshold);
        __GovernorCountingSimple_init();
        __GovernorVotes_init(token);
        __GovernorVotesQuorumFraction_init(5100);
        __GovernorStorage_init();

    }

    function hasVoted(
        uint256 proposalId,
        address account
    ) public view virtual override returns (bool) {
        return _proposalVotes[proposalId].hasVoted[account];
    }

    function proposalVotes(
        uint256 proposalId
    )
        public
        view
        virtual
        returns (uint256 againstVotes, uint256 forVotes, uint256 abstainVotes)
    {
        ProposalVote storage proposalVote = _proposalVotes[proposalId];
        return (
            proposalVote.againstVotes,
            proposalVote.forVotes,
            proposalVote.abstainVotes
        );
    }

    function _quorumReached(
        uint256 proposalId
    ) internal view virtual override returns (bool) {
        ProposalVote storage proposalVote = _proposalVotes[proposalId];

        return
            quorum(proposalSnapshot(proposalId)) <=
            proposalVote.forVotes + proposalVote.abstainVotes;
    }

    function _voteSucceeded(
        uint256 proposalId
    ) internal view virtual override returns (bool) {
        ProposalVote storage proposalVote = _proposalVotes[proposalId];

        return proposalVote.forVotes > proposalVote.againstVotes;
    }

    function _countVote(
        uint256 proposalId,
        address account,
        uint8 support,
        uint256 weight,
        bytes memory // params
    ) internal virtual override returns (uint256) {
        ProposalVote storage proposalVote = _proposalVotes[proposalId];

        // Allow user to cast vote with opinion and type "Deliberate" to signal that they are not voting
        if (support == uint8(VoteType.Deliberate)) {
            return 0;
        }

        if (proposalVote.hasVoted[account]) {
            revert GovernorAlreadyCastVote(account);
        }

        proposalVote.hasVoted[account] = true;

        if (support == uint8(VoteType.Against)) {
            proposalVote.againstVotes += weight;
        } else if (support == uint8(VoteType.For)) {
            proposalVote.forVotes += weight;
        } else if (support == uint8(VoteType.Abstain)) {
            proposalVote.abstainVotes += weight;
        } else {
            revert GovernorInvalidVoteType();
        }
        return weight;
    }

    // The following functions are overrides required by Solidity.

    function votingDelay()
        public
        view
        override(GovernorUpgradeable, GovernorSettingsUpgradeable)
        returns (uint256)
    {
        return super.votingDelay();
    }

    function votingPeriod()
        public
        view
        override(GovernorUpgradeable, GovernorSettingsUpgradeable)
        returns (uint256)
    {
        return super.votingPeriod();
    }

    function proposalThreshold()
        public
        view
        override(GovernorUpgradeable, GovernorSettingsUpgradeable)
        returns (uint256)
    {
        return super.proposalThreshold();
    }

    function propose(
        address[] memory targets,
        uint256[] memory values,
        bytes[] memory calldatas,
        string memory description
    ) public override(GovernorUpgradeable) returns (uint256) {
        address proposer = _msgSender();

        if (!_isValidDescriptionForProposer(proposer, description)) {
            revert GovernorRestrictedProposer(proposer);
        }

        uint256 proposerVotes = getVotes(proposer, clock() - 1);
        uint256 votesThreshold = proposalThreshold();

        if ( proposerVotes < votesThreshold ) {
            revert GovernorInsufficientProposerVotes(
                proposer,
                proposerVotes,
                votesThreshold
            );
        }

        return _propose(targets, values, calldatas, description, proposer);
    }

    function _propose(
        address[] memory targets,
        uint256[] memory values,
        bytes[] memory calldatas,
        string memory description,
        address proposer
    )
        internal
        override(GovernorUpgradeable, GovernorStorageUpgradeable)
        returns (uint256)
    {
        return
            super._propose(targets, values, calldatas, description, proposer);
    }

    function proposalCount()
        public
        view
        override(IVirtualDAO, GovernorStorageUpgradeable)
        returns (uint256)
    {
        return super.proposalCount();
    }

    function scoreOf(address account) public view returns (uint256) {
        return _scores[account].latest();
    }

    function getPastScore(
        address account,
        uint256 timepoint
    ) external view returns (uint256) {
        uint48 currentTimepoint = clock();
        if (timepoint >= currentTimepoint) {
            revert ERC5805FutureLookup(timepoint, currentTimepoint);
        }
        return _scores[account].upperLookupRecent(SafeCast.toUint48(timepoint));
    }

    function _castVote(
        uint256 proposalId,
        address account,
        uint8 support,
        string memory reason,
        bytes memory params
    ) internal override returns (uint256) {
        bool votedPreviously = hasVoted(proposalId, account);

        uint256 weight = super._castVote(
            proposalId,
            account,
            support,
            reason,
            params
        );

        if (!votedPreviously && hasVoted(proposalId, account)) {
            ++_totalScore;
            _scores[account].push(
                SafeCast.toUint48(block.number),
                SafeCast.toUint208(scoreOf(account)) + 1
            );
        }

        if (support == 1) {
            _tryAutoExecute(proposalId);
        }

        return weight;
    }

    // Auto execute when forVotes == totalSupply
    function _tryAutoExecute(uint256 proposalId) internal {
        (, uint256 forVotes, ) = proposalVotes(proposalId);
        if (
            forVotes == token().getPastTotalSupply(proposalSnapshot(proposalId))
        ) {
            execute(proposalId);
        }
    }

    function quorum(
        uint256 blockNumber
    )
        public
        view
        override(GovernorUpgradeable, GovernorVotesQuorumFractionUpgradeable)
        returns (uint256)
    {
        return super.quorum(blockNumber);
    }

    function quorumDenominator() public pure override returns (uint256) {
        return 10000;
    }

    function state(
        uint256 proposalId
    ) public view override(GovernorUpgradeable) returns (ProposalState) {
        // Allow early execution when reached 100% for votes
        ProposalState currentState = super.state(proposalId);
        if (currentState == ProposalState.Active) {
            (, uint256 forVotes, ) = proposalVotes(proposalId);
            if (
                forVotes ==
                token().getPastTotalSupply(proposalSnapshot(proposalId))
            ) {
                return ProposalState.Succeeded;
            }
        }
        return currentState;
    }

    function totalScore() public view override returns (uint256) {
        return _totalScore;
    }
}
