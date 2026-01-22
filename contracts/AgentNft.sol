// SPDX-License-Identifier: MIT
pragma solidity >=0.8.20;

import "@openzeppelin/contracts/governance/extensions/GovernorVotes.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC5805} from "@openzeppelin/contracts/interfaces/IERC5805.sol";
import "@openzeppelin/contracts-upgradeable/token/ERC721/ERC721Upgradeable.sol";
import "@openzeppelin/contracts-upgradeable/token/ERC721/extensions/ERC721URIStorageUpgradeable.sol";
import "@openzeppelin/contracts/token/ERC721/extensions/IERC721Enumerable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts/interfaces/IERC5805.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts/governance/IGovernor.sol";
import "@openzeppelin/contracts/governance/utils/IVotes.sol";

interface IValidatorRegistry {
    event NewValidator(uint256 virtualId, address account);

    function isValidator(
        uint256 virtualId,
        address account
    ) external view returns (bool);

    function validatorScore(
        uint256 virtualId,
        address validator
    ) external view returns (uint256);

    function getPastValidatorScore(
        uint256 virtualId,
        address validator,
        uint256 timepoint
    ) external view returns (uint256);

    function validatorCount(uint256 virtualId) external view returns (uint256);

    function validatorAt(
        uint256 virtualId,
        uint256 index
    ) external view returns (address);

    function totalUptimeScore(
        uint256 virtualId
    ) external view returns (uint256);

    function addValidator(uint256 virtualId, address validator) external;
}

interface IAgentNft is IValidatorRegistry {
    struct VirtualInfo {
        address dao; // Agent DAO can update the agent metadata
        address token;
        address founder;
    }

    event CoresUpdated(uint256 virtualId, uint8[] coreTypes);

    struct VirtualLP {
        address pool; // Liquidity pool for the agent
        address veToken; // Voting escrow token
    }

    function mint(
        uint256 id,
        address to,
        string memory newTokenURI,
        address payable theDAO,
        address founder,
        address pool,
        address token
    ) external returns (uint256);

    function stakingTokenToVirtualId(
        address daoToken
    ) external view returns (uint256);

    function virtualInfo(
        uint256 virtualId
    ) external view returns (VirtualInfo memory);

    function tokenVirtualInfo(
        address _token
    ) external view returns (VirtualInfo memory);

    function virtualLP(
        uint256 virtualId
    ) external view returns (VirtualLP memory);

    function totalSupply() external view returns (uint256);

    function totalStaked(uint256 virtualId) external view returns (uint256);

    function getVotes(
        uint256 virtualId,
        address validator
    ) external view returns (uint256);

    function totalProposals(uint256 virtualId) external view returns (uint256);

    function nextVirtualId() external view returns (uint256);

    function isBlacklisted(uint256 virtualId) external view returns (bool);

}

interface IAgentDAO {
    function initialize(
        string memory name,
        IVotes token,
        address agentNft,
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

contract AgentNft is
    IAgentNft,
    Initializable,
    ERC721Upgradeable,
    ERC721URIStorageUpgradeable,
    AccessControlUpgradeable
{
    uint256 private _nextVirtualId;
    mapping(address => uint256) private _stakingTokenToVirtualId;

    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant VALIDATOR_ADMIN_ROLE =
        keccak256("VALIDATOR_ADMIN_ROLE"); // Validator admin can manage validators for all personas
    
    mapping(uint256 virtualId => mapping(address account => bool isValidator)) private _validatorsMap;
    mapping(address account => mapping(uint256 virtualId => uint256 score)) private _baseValidatorScore;
    mapping(uint256 virtualId => address[] validators) private _validators;

    function(uint256, address) view returns (uint256) private _getScoreOf;
    function(uint256) view returns (uint256) private _getMaxScore;
    function(uint256, address, uint256) view returns (uint256) private _getPastScore;

    modifier onlyVirtualDAO(uint256 virtualId) {
        require(
            _msgSender() == virtualInfos[virtualId].dao,
            "Caller is not VIRTUAL DAO"
        );
        _;
    }

    mapping(uint256 => VirtualInfo) public virtualInfos;

    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    mapping(uint256 => bool) private _blacklists;
    mapping(uint256 => VirtualLP) public virtualLPs;
    mapping(address => uint256) private _tokenId;

    event AgentBlacklisted(uint256 indexed virtualId, bool value);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        //_disableInitializers(); 
    }

    function initialize(address defaultAdmin) public initializer {
        __ERC721_init("Agent", "AGENT");
        __ERC721URIStorage_init();
        __ValidatorRegistry_init(
            _validatorScoreOf,
            totalProposals,
            _getPastValidatorScore
        );
        __AccessControl_init();
        _grantRole(DEFAULT_ADMIN_ROLE, defaultAdmin);
        _grantRole(VALIDATOR_ADMIN_ROLE, defaultAdmin);
        _grantRole(ADMIN_ROLE, defaultAdmin);
        _nextVirtualId = 1;
    }

    function nextVirtualId() public view returns (uint256) {
        return _nextVirtualId;
    }

    function mint(
        uint256 virtualId,
        address to,
        string memory newTokenURI,
        address payable theDAO,
        address founder,
        address pool,
        address token
    ) external onlyRole(MINTER_ROLE) returns (uint256) {
        require(virtualId == _nextVirtualId, "Invalid virtualId");
        _nextVirtualId++;
        _mint(to, virtualId);
        _setTokenURI(virtualId, newTokenURI);
        VirtualInfo storage info = virtualInfos[virtualId];
        info.dao = theDAO;
        info.founder = founder;
        IERC5805 daoToken = theDAO == address(0) ? IERC5805(address(0)) : GovernorVotes(theDAO).token();
        info.token = token;

        _tokenId[token] = virtualId;

        VirtualLP storage lp = virtualLPs[virtualId];
        lp.pool = pool;
        lp.veToken = address(daoToken);

        _stakingTokenToVirtualId[address(daoToken)] = virtualId;
        _addValidator(virtualId, founder);
        _initValidatorScore(virtualId, founder);
        return virtualId;
    }

    function virtualInfo(
        uint256 virtualId
    ) public view returns (VirtualInfo memory) {
        return virtualInfos[virtualId];
    }

    function tokenVirtualInfo(
        address _token
    ) public view returns (VirtualInfo memory) {
        return virtualInfos[_tokenId[_token]];
    }

    function virtualLP(
        uint256 virtualId
    ) public view returns (VirtualLP memory) {
        return virtualLPs[virtualId];
    }

    // Get VIRTUAL ID of a staking token
    function stakingTokenToVirtualId(
        address stakingToken
    ) external view returns (uint256) {
        return _stakingTokenToVirtualId[stakingToken];
    }

    function addValidator(uint256 virtualId, address validator) public {
        if (isValidator(virtualId, validator)) {
            return;
        }
        _addValidator(virtualId, validator);
        _initValidatorScore(virtualId, validator);
    }

    function _validatorScoreOf(
        uint256 virtualId,
        address account
    ) internal view returns (uint256) {
        VirtualInfo memory info = virtualInfos[virtualId];
        IAgentDAO dao = IAgentDAO(info.dao);
        return info.dao == address(0) ? 0 : dao.scoreOf(account);
    }

    function _getPastValidatorScore(
        uint256 virtualId,
        address account,
        uint256 timepoint
    ) internal view returns (uint256) {
        VirtualInfo memory info = virtualInfos[virtualId];
        IAgentDAO dao = IAgentDAO(info.dao);
        return info.dao == address(0) ? 0 : dao.getPastScore(account, timepoint);
    }

    function totalProposals(uint256 virtualId) public view returns (uint256) {
        VirtualInfo memory info = virtualInfos[virtualId];
        IAgentDAO dao = IAgentDAO(info.dao);
        return info.dao == address(0) ? 0 : dao.proposalCount();
    }

    function setTokenURI(
        uint256 virtualId,
        string memory newTokenURI
    ) public onlyVirtualDAO(virtualId) {
        return _setTokenURI(virtualId, newTokenURI);
    }

    function setDAO(uint256 virtualId, address newDAO) public {
        require(
            _msgSender() == virtualInfos[virtualId].dao,
            "Caller is not VIRTUAL DAO"
        );
        VirtualInfo storage info = virtualInfos[virtualId];
        info.dao = newDAO;
    }

    function totalStaked(uint256 virtualId) public view returns (uint256) {
        return IERC20(virtualLPs[virtualId].veToken).totalSupply();
    }

    function getVotes(
        uint256 virtualId,
        address validator
    ) public view returns (uint256) {
        return IERC5805(virtualLPs[virtualId].veToken).getVotes(validator);
    }

    // The following functions are overrides required by Solidity.

    function tokenURI(
        uint256 tokenId
    )
        public
        view
        override(ERC721Upgradeable, ERC721URIStorageUpgradeable)
        returns (string memory)
    {
        return super.tokenURI(tokenId);
    }

    function supportsInterface(
        bytes4 interfaceId
    )
        public
        view
        override(
            ERC721Upgradeable,
            ERC721URIStorageUpgradeable,
            AccessControlUpgradeable
        )
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }

    function totalSupply() public view returns (uint256) {
        return _nextVirtualId - 1;
    }

    function isBlacklisted(uint256 virtualId) public view returns (bool) {
        return _blacklists[virtualId];
    }

    function setBlacklist(
        uint256 virtualId,
        bool value
    ) public onlyRole(ADMIN_ROLE) {
        _blacklists[virtualId] = value;
        emit AgentBlacklisted(virtualId, value);
    }

    function migrateScoreFunctions() public onlyRole(ADMIN_ROLE) {
        _migrateScoreFunctions(
            _validatorScoreOf,
            totalProposals,
            _getPastValidatorScore
        );
    }

    function migrateVirtual(
        uint256 virtualId,
        address dao,
        address token,
        address pool,
        address veToken
    ) public onlyRole(ADMIN_ROLE) {
        VirtualInfo storage info = virtualInfos[virtualId];
        info.dao = dao;
        info.token = token;

        VirtualLP storage lp = virtualLPs[virtualId];
        lp.pool = pool;
        lp.veToken = veToken;

        _stakingTokenToVirtualId[address(veToken)] = virtualId;
    }

    function __ValidatorRegistry_init(
        function(uint256, address) view returns (uint256) getScoreOf_,
        function(uint256) view returns (uint256) getMaxScore_,
        function(uint256, address, uint256) view returns (uint256) getPastScore_
    ) internal onlyInitializing {
        _getScoreOf = getScoreOf_;
        _getMaxScore = getMaxScore_;
        _getPastScore = getPastScore_;
    }

    function isValidator(
        uint256 virtualId,
        address account
    ) public view returns (bool) {
        return _validatorsMap[virtualId][account];
    }

    function _addValidator(uint256 virtualId, address validator) internal {
        _validatorsMap[virtualId][validator] = true;
        _validators[virtualId].push(validator);
        emit NewValidator(virtualId, validator);
    }

    function _initValidatorScore(
        uint256 virtualId,
        address validator
    ) internal {
        _baseValidatorScore[validator][virtualId] = _getMaxScore(virtualId);
    }

    function validatorScore(
        uint256 virtualId,
        address validator
    ) public view virtual returns (uint256) {
        return
            _baseValidatorScore[validator][virtualId] +
            _getScoreOf(virtualId, validator);
    }

    function getPastValidatorScore(
        uint256 virtualId,
        address validator,
        uint256 timepoint
    ) public view virtual returns (uint256) {
        return
            _baseValidatorScore[validator][virtualId] +
            _getPastScore(virtualId, validator, timepoint);
    }

    function validatorCount(uint256 virtualId) public view returns (uint256) {
        return _validators[virtualId].length;
    }

    function validatorAt(
        uint256 virtualId,
        uint256 index
    ) public view returns (address) {
        return _validators[virtualId][index];
    }

    function totalUptimeScore(uint256 virtualId) public view returns (uint256) {
        uint256 totalScore = 0;
        for (uint256 i = 0; i < validatorCount(virtualId); i++) {
            totalScore += validatorScore(virtualId, validatorAt(virtualId, i));
        }
        return totalScore;
    }

    function _migrateScoreFunctions(
        function(uint256, address) view returns (uint256) getScoreOf_,
        function(uint256) view returns (uint256) getMaxScore_,
        function(uint256, address, uint256) view returns (uint256) getPastScore_
    ) internal {
        _getScoreOf = getScoreOf_;
        _getMaxScore = getMaxScore_;
        _getPastScore = getPastScore_;
    }
}
